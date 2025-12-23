export class AudioContextManager {
  private audioContext: AudioContext | null = null;
  private workletNode: AudioWorkletNode | null = null;
  private stream: MediaStream | null = null;
  private nextStartTime: number = 0;
  private activeSources: AudioBufferSourceNode[] = [];

  constructor() {
    // Initialize IPC listeners for incoming audio
    // @ts-ignore
    window.electronAPI.onAudioChunk((base64Audio: string) => {
      this.playAudioChunk(base64Audio);
    });
  }

  async start() {
    this.nextStartTime = 0;
    this.audioContext = new AudioContext({ sampleRate: 16000 }); // Force 16kHz if possible, or resample
    await this.audioContext.audioWorklet.addModule(
      "src/renderer/audio/audio-processor.js",
    );

    try {
      this.stream = await navigator.mediaDevices.getUserMedia({
        audio: {
          channelCount: 1,
          sampleRate: 16000,
          echoCancellation: true,
          noiseSuppression: true,
          autoGainControl: true,
        },
      });

      const source = this.audioContext.createMediaStreamSource(this.stream);
      this.workletNode = new AudioWorkletNode(
        this.audioContext,
        "audio-processor",
      );

      this.workletNode.port.onmessage = (event) => {
        const pcmBuffer = event.data;
        // Convert ArrayBuffer to Base64
        const base64 = this.arrayBufferToBase64(pcmBuffer);
        // @ts-ignore
        window.electronAPI.sendAudioChunk(base64);
      };

      source.connect(this.workletNode);
      this.workletNode.connect(this.audioContext.destination); // Connect to destination to keep it alive, but maybe mute it to avoid self-hearing?
      // Actually, we don't want to hear ourselves.
      // source.connect(workletNode) is enough if worklet returns true.
      // But some browsers need connection to destination.
      // Let's disconnect from destination for input path.
      this.workletNode.disconnect();
    } catch (err) {
      console.error("Error accessing microphone:", err);
    }
  }

  playAudioChunk(base64Audio: string) {
    if (!this.audioContext) return;

    const arrayBuffer = this.base64ToArrayBuffer(base64Audio);
    const int16Array = new Int16Array(arrayBuffer);
    const float32Array = new Float32Array(int16Array.length);

    // Convert Int16 PCM to Float32
    for (let i = 0; i < int16Array.length; i++) {
      float32Array[i] = int16Array[i] / 32768;
    }

    const buffer = this.audioContext.createBuffer(
      1,
      float32Array.length,
      24000,
    ); // Gemini output is often 24kHz
    buffer.copyToChannel(float32Array, 0);

    const source = this.audioContext.createBufferSource();
    source.buffer = buffer;
    source.connect(this.audioContext.destination);

    // Track active source
    this.activeSources.push(source);
    source.onended = () => {
      this.activeSources = this.activeSources.filter((s) => s !== source);
    };

    // Simple scheduling to avoid gaps
    const currentTime = this.audioContext.currentTime;
    if (this.nextStartTime < currentTime) {
      this.nextStartTime = currentTime;
    }
    source.start(this.nextStartTime);
    this.nextStartTime += buffer.duration;
  }

  stopPlayback() {
    this.activeSources.forEach((source) => {
      try {
        source.stop();
      } catch (e) {
        // Source might have already stopped
      }
    });
    this.activeSources = [];
    this.nextStartTime = 0;
  }

  stop() {
    this.stopPlayback();
    this.stream?.getTracks().forEach((track) => track.stop());
    this.audioContext?.close();
  }

  private arrayBufferToBase64(buffer: ArrayBuffer): string {
    let binary = "";
    const bytes = new Uint8Array(buffer);
    const len = bytes.byteLength;
    for (let i = 0; i < len; i++) {
      binary += String.fromCharCode(bytes[i]);
    }
    return window.btoa(binary);
  }

  private base64ToArrayBuffer(base64: string): ArrayBuffer {
    const binaryString = window.atob(base64);
    const len = binaryString.length;
    const bytes = new Uint8Array(len);
    for (let i = 0; i < len; i++) {
      bytes[i] = binaryString.charCodeAt(i);
    }
    return bytes.buffer;
  }
}
