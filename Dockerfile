# ---------- Stage 1: build React client ----------
FROM node:22-slim AS client-build
WORKDIR /client
COPY client/package*.json ./
RUN npm ci
COPY client/ ./
RUN npm run build

# ---------- Stage 2: Node server + static client ----------
FROM node:22-slim
ENV NODE_ENV=production PORT=3001
WORKDIR /app/server

# --ignore-scripts: bỏ build native msnodesqlv8 (chỉ dùng cho Windows Auth, không cần trên Linux)
COPY server/package*.json ./
RUN npm ci --omit=dev --ignore-scripts && npm cache clean --force

COPY server/src ./src
COPY server/scripts ./scripts
COPY --from=client-build /client/dist /app/client/dist
COPY docker/entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh && mkdir -p /data && chown -R node:node /data /app

USER node
EXPOSE 3001
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s \
  CMD node -e "fetch('http://127.0.0.1:'+process.env.PORT+'/').then(r=>process.exit(r.status<500?0:1)).catch(()=>process.exit(1))"
ENTRYPOINT ["/entrypoint.sh"]
