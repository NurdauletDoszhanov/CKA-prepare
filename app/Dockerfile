FROM node:22.13.1-alpine

WORKDIR /usr/src/app

COPY package*.json ./
RUN npm ci --omit=dev

COPY src ./src
COPY public ./public

USER node

EXPOSE 8080

CMD ["node", "src/server.js"]
