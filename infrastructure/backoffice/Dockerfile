FROM node:24-bookworm-slim
WORKDIR /srv
ENV NEXT_TELEMETRY_DISABLED=1
COPY package*.json ./
RUN npm ci --no-fund --no-audit
COPY . .
RUN NODE_OPTIONS=--max-old-space-size=1280 npm run build && chmod -R go+rX /srv
ENV NODE_ENV=production
USER node
CMD ["sh","-ec","OFFICE_GATE=$(cat /gate); export OFFICE_GATE; exec node node_modules/next/dist/bin/next start --hostname 127.0.0.1 --port 3141"]
