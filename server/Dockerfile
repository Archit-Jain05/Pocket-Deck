FROM node:24-alpine
WORKDIR /app
COPY server.mjs .
RUN mkdir /data && chown node:node /data
ENV DB=/data/pocketdesk.db PORT=8081 NODE_NO_WARNINGS=1
USER node
EXPOSE 8081
CMD ["node", "server.mjs"]
