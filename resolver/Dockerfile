FROM node:22-alpine

# Install Python runtime, ffmpeg, and latest standalone yt-dlp binary
RUN apk add --no-cache python3 ffmpeg curl ca-certificates && \
    curl -fsSL https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp -o /usr/local/bin/yt-dlp && \
    chmod a+rx /usr/local/bin/yt-dlp

WORKDIR /app

COPY package.json server.js ./

ENV NODE_ENV=production \
    HOST=0.0.0.0 \
    PORT=3010 \
    YTDLP_BIN=yt-dlp

EXPOSE 3010

USER node

HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
    CMD curl -fsS http://127.0.0.1:${PORT}/health || exit 1

CMD ["node", "server.js"]
