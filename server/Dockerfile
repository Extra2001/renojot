FROM golang:1.27.0-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/renojot .

FROM alpine:3.23
RUN addgroup -S -g 10001 renojot && adduser -S -D -H -u 10001 -G renojot renojot \
    && mkdir -p /data /work && chown renojot:renojot /data /work && chmod 700 /data /work
COPY --from=build /out/renojot /usr/local/bin/renojot
USER 10001:10001
ENV RENOJOT_DATA_DIR=/data TMPDIR=/work
EXPOSE 8090
HEALTHCHECK --interval=30s --start-period=10s --timeout=5s --retries=3 \
  CMD wget -qO- http://127.0.0.1:8090/api/renovation/v1/health | grep -q '"status":"ok"' || exit 1
ENTRYPOINT ["renojot"]
CMD ["serve", "--http=0.0.0.0:8090"]
