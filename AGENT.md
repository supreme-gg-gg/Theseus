# Agent Background: Of Sand and Stars

## Project Overview

An AI Podcast Co-host application built with **Electron**, **React**, and the **Gemini Live API**. The agent (Gemini) acts as a "Silent Researcher," providing real-time data and interjecting only when necessary.

## Tech Stack

- **Framework**: Electron + Vite + React + TypeScript.
- **AI SDK**: `@google/genai` (Gemini 2.0 Flash).
- **Audio**: Web Audio API (Renderer) for capture and playback.
- **Styling**: Vanilla CSS with a "Deep Space" theme (Blue, Dark Purple, Sand). **Avoid Green.**

## Core Architecture

- **Main Process (`src/main/main.ts`)**: Manages the Gemini Live WebSocket connection, session resumption, and context compression.
- **Renderer Process (`src/renderer`)**: Handles audio processing (`AudioContextManager.ts`) and UI state.
- **IPC Bridge (`src/preload/index.ts`)**: Exposes event listeners to the renderer. **Note**: Listeners return cleanup functions that MUST be called in `useEffect` returns.

## Key Features

- **Silent Researcher**: System instructions prioritize passive listening and tool usage (`display_research_card`).
- **Session Management**: Uses `contextWindowCompression` for unlimited length and `sessionResumption` for seamless reconnection (~10 min resets).
- **VAD & Interruption**: Client-side audio stop and `audioStreamEnd` flushing for natural flow.
- **Token Tracking**: Real-time cost and token usage monitoring.

## Critical Implementation Details

- **Sandbox**: `sandbox: false` is set in `main.ts` to resolve macOS-specific Electron issues.
- **External Dependencies**: `@google/genai`, `ws`, `bufferutil`, and `utf-8-validate` are externalized in `vite.config.ts`.
- **Cleanup**: Always clean up IPC listeners in React components to prevent duplicate event handling.
