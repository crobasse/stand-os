FROM alpine:3.24
RUN apk add --no-cache dnsmasq
# -k: stay in foreground, config mounted at /etc/dnsmasq.conf
ENTRYPOINT ["dnsmasq", "-k", "--conf-file=/etc/dnsmasq.conf"]
