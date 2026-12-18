FROM node:22-alpine
WORKDIR /app
COPY index.html serveur.mjs ./
USER node
ENV PORT=8080
EXPOSE 8080
HEALTHCHECK --interval=60s --timeout=5s CMD wget -qO- http://127.0.0.1:8080/sante >/dev/null || exit 1
CMD ["node", "serveur.mjs"]
