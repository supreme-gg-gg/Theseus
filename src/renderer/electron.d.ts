export interface IElectronAPI {
  onTokenUpdate: (callback: (data: any) => void) => () => void;
  onResearchData: (callback: (data: any) => void) => () => void;
  onOpenUrl: (callback: (data: any) => void) => () => void;
  onAgentSpeaking: (callback: (isSpeaking: boolean) => void) => () => void;
  onModelEvent: (callback: (event: any) => void) => () => void;
  sendAudioChunk: (chunk: string) => void;
  onAudioChunk: (callback: (chunk: string) => void) => () => void;
  startSession: () => void;
  resumeSession: () => void;
  stopSession: () => void;
}

declare global {
  interface Window {
    electronAPI: IElectronAPI;
  }
}
