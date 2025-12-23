# Theseus, the AI Podcast Co-Host

Theseus is the experimental AI-cohost for Of Sand and Stars (Season 2), a podcast about life and the human condition in technological era. Theseus is the experimental, open-source version of EverythingHuman's AI conversational agent, expected to launch for production and commercial use in 2026 Q1.

## Features

- Google's Gemini Live API to provide real-time research and insights during a podcast conversation
- Perform actions in the background like research, presenting findings and ideas, showing URL contents, etc.
- Take notes and organise ideas discussed in the conversation, suggest topics and directions to explore
- Optimized for long-form conversation lasting up to hours with session resumption, long-context, and context compression

## Installation

- Clone the repository
- Install dependencies: `npm install`
- Set up environment variables `GEMINI_API_KEY`, in the future we will try to use ephemeral tokens
- Run the application: `npm run dev`
- The application will start and open a window with the AI co-host interface
- Use the interface to interact with the AI co-host
- Build the application: `npm run build`
- The application will be built in the `dist` directory
