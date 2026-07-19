FROM node:22.13.1-alpine

ARG K3D_VERSION=5.9.0
ARG K3D_SHA256=06d8f25bc3a971c4eb29e0ff08429b180402db0f4dec838c9eac427e296800a0
ARG KUBECTL_VERSION=1.35.5
ARG KUBECTL_SHA256=90f75ea6ecc9ea5633262e1c0b83a40560003b30fc94a04cb099404fcef0c224

RUN apk add --no-cache bash ca-certificates curl docker-cli jq

RUN curl -fsSL "https://github.com/k3d-io/k3d/releases/download/v${K3D_VERSION}/k3d-linux-amd64" -o /usr/local/bin/k3d \
  && echo "${K3D_SHA256}  /usr/local/bin/k3d" | sha256sum -c - \
  && chmod +x /usr/local/bin/k3d

RUN curl -fsSL "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/amd64/kubectl" -o /usr/local/bin/kubectl \
  && echo "${KUBECTL_SHA256}  /usr/local/bin/kubectl" | sha256sum -c - \
  && chmod +x /usr/local/bin/kubectl

WORKDIR /usr/src/facilitator

COPY facilitator/package*.json ./
RUN npm ci --omit=dev

COPY facilitator/scripts ./scripts
COPY facilitator/src ./src
COPY labs ./labs

RUN chmod +x scripts/*.sh \
 && find labs -name '*.sh' -exec chmod +x {} +

EXPOSE 8081

CMD ["node", "src/server.js"]
