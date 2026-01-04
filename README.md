# Theseus, the AI Podcast Co-Host

Theseus is the AI-cohost for Of Sand and Stars (Season 2), a podcast about life and the human condition in technological era. Theseus is experimental and open-source.

<img width="85%" alt="Screenshot 2026-01-03 at 7 00 03 pm" src="https://github.com/user-attachments/assets/d74a71f3-d1de-4a11-8d7c-147900fe50b5" />

## What Theseus Can Do

1. **Long-form Conversational AI**: Optimized for multi-hour discussions with persistent session and context management.
2. **Real-time Research & Fact-checking**: Delivers background insights, multimedia, and proactive sourced corrections.
3. **Dynamic Ideation & Note-taking**: Organizes conversation threads and suggests new topics to explore.

## Why We Built Theseus

During Season 1, manual research often impeded the flow of deep discussion, leaving spontaneous topics without the necessary context or depth. We built Theseus to automate this process, providing real-time insights so hosts can stay fully engaged in the conversation.

The project's mission is to leverage audio-native models, search grounding, and computer use to enrich in-person dialogue and enhance podcast production without sacrificing quality.

## Limitations

Gemini Live API's server-side VAD cancels pending tasks and model response streaming if a speaker interrupts, which makes the AI co-host less responsive. A potential solution could be implementing client-side VAD to allow background processing during speech. We welcome community contributions on this as Gemini Live API is quite new.

## Usage

- Install dependencies: `npm install`
- Set up environment variables `GEMINI_API_KEY`, in the future we will try to use ephemeral tokens
- Run the application: `npm run dev`
- This launches the electron application with an interface for the AI co-host
- Build the application: `npm run build`
- The application will be built in the `dist` directory

## Testing

We love testing in prod. We have been testing this during our podcast. When developing, you can test with another person or another voice AI agent (e.g. Gemini, ChatGPT) and simulate podcast conversation.

## Contributions

We welcome contributions to the project. This project will always remain open-source, free, and not-for-profit.
