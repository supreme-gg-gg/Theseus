import { contextBridge, ipcRenderer } from "electron";

contextBridge.exposeInMainWorld("electronAPI", {
  onTokenUpdate: (callback: (data: any) => void) => {
    const listener = (_event: any, value: any) => callback(value);
    ipcRenderer.on("token-update", listener);
    return () => ipcRenderer.removeListener("token-update", listener);
  },
  onResearchData: (callback: (data: any) => void) => {
    const listener = (_event: any, value: any) => callback(value);
    ipcRenderer.on("research-data", listener);
    return () => ipcRenderer.removeListener("research-data", listener);
  },
  onOpenUrl: (callback: (data: any) => void) => {
    const listener = (_event: any, value: any) => callback(value);
    ipcRenderer.on("open-url", listener);
    return () => ipcRenderer.removeListener("open-url", listener);
  },
  onAgentSpeaking: (callback: (isSpeaking: boolean) => void) => {
    const listener = (_event: any, value: boolean) => callback(value);
    ipcRenderer.on("agent-speaking", listener);
    return () => ipcRenderer.removeListener("agent-speaking", listener);
  },
  onModelEvent: (callback: (event: any) => void) => {
    const listener = (_event: any, value: any) => callback(value);
    ipcRenderer.on("model-event", listener);
    return () => ipcRenderer.removeListener("model-event", listener);
  },
  sendAudioChunk: (chunk: string) => ipcRenderer.send("audio-chunk", chunk),
  onAudioChunk: (callback: (chunk: string) => void) => {
    const listener = (_event: any, value: string) => callback(value);
    ipcRenderer.on("audio-chunk", listener);
    return () => ipcRenderer.removeListener("audio-chunk", listener);
  },
  startSession: () => ipcRenderer.send("start-session"),
  resumeSession: () => ipcRenderer.send("resume-session"),
  stopSession: () => ipcRenderer.send("stop-session"),
});
