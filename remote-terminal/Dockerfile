FROM alpine:3.22

ARG KUBECTL_VERSION=1.35.5
ARG KUBECTL_SHA256=90f75ea6ecc9ea5633262e1c0b83a40560003b30fc94a04cb099404fcef0c224
ARG TTYD_VERSION=1.7.7
ARG TTYD_SHA256=8a217c968aba172e0dbf3f34447218dc015bc4d5e59bf51db2f2cd12b7be4f55

RUN apk add --no-cache bash ca-certificates curl jq less nano vim

RUN curl -fsSL "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/amd64/kubectl" -o /usr/local/bin/kubectl \
  && echo "${KUBECTL_SHA256}  /usr/local/bin/kubectl" | sha256sum -c - \
  && chmod +x /usr/local/bin/kubectl

RUN curl -fsSL "https://github.com/tsl0922/ttyd/releases/download/${TTYD_VERSION}/ttyd.x86_64" -o /usr/local/bin/ttyd \
  && echo "${TTYD_SHA256}  /usr/local/bin/ttyd" | sha256sum -c - \
  && chmod +x /usr/local/bin/ttyd

RUN adduser -D -s /bin/bash candidate \
  && mkdir -p /home/candidate/.kube \
  && chown -R candidate:candidate /home/candidate

COPY jumphost/bashrc /home/candidate/.bashrc
COPY jumphost/motd /etc/motd
COPY remote-terminal/entrypoint.sh /usr/local/bin/terminal-entrypoint
COPY remote-terminal/session.sh /usr/local/bin/terminal-session

RUN chmod +x /usr/local/bin/terminal-entrypoint /usr/local/bin/terminal-session \
  && chown candidate:candidate /home/candidate/.bashrc

USER candidate
WORKDIR /home/candidate

EXPOSE 7681

ENTRYPOINT ["/usr/local/bin/terminal-entrypoint"]
