# Development Guide - AI Podcast Assistant

This document describes the project architecture, build process, and development workflow.

## Architecture Overview

The application is built using **Electron**, **Vite**, and **React**. It utilizes the **Gemini Live API** via the `@google/genai` SDK.

### Audio Pipeline

To ensure maximum robustness and avoid native module compilation issues, the audio pipeline is implemented using the **Web Audio API** in the Renderer process:

1.  **Capture**: `AudioContextManager` captures microphone input.
2.  **Processing**: An `AudioWorklet` (`audio-processor.js`) downsamples the input to 16kHz PCM.
3.  **Streaming**: PCM chunks are sent via IPC (`sendAudioChunk`) to the Main process.
4.  **API Integration**: The Main process forwards these chunks to Gemini via a WebSocket session.
5.  **Playback**: Gemini's audio responses are sent back via IPC (`onAudioChunk`) and played using `AudioContext` scheduling.

## Prerequisites

- **Node.js**: v18 or higher.
- **npm**: v9 or higher.
- **Gemini API Key**: Obtain one from the [Google AI Studio](https://aistudio.google.com/).

## Setup & Installation

1.  **Clone the repository**:

    ```bash
    git clone <repository-url>
    cd ai-podcast-cohost
    ```

2.  **Install dependencies**:

    ```bash
    npm install
    ```

3.  **Configure environment variables**:
    Create a `.env` file or export the key in your terminal:
    ```bash
    export GEMINI_API_KEY='your-api-key-here'
    ```

## Development Workflow

### Running in Development Mode

Starts the Vite dev server and launches Electron with hot-reload for the renderer.

```bash
npm run dev
```

### Building for Production

Compiles the TypeScript code, builds the React frontend, and packages the Electron app.

```bash
npm run build
```

## Project Structure

- `src/main/`: Main process logic (Gemini connection, IPC handlers).
- `src/renderer/`: React frontend and Web Audio API logic.
- `src/preload/`: IPC bridge between Main and Renderer.
- `src/renderer/audio/`: AudioWorklet and AudioContext management.

## Troubleshooting

- **AudioContext Suspended**: Browsers often block audio until a user interaction occurs. If audio doesn't start, click anywhere in the app window.
- **API Errors**: Ensure your `GEMINI_API_KEY` is valid and has access to the `gemini-2.5-flash-native-audio-preview-12-2025` model.
