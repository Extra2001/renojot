FROM --platform=$BUILDPLATFORM golang:1.27.0-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
ARG TARGETARCH
RUN CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH go build -trimpath -ldflags="-s -w" -o /out/renojot .

FROM alpine:3.23 AS runtime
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

# 使用 --target with-web --build-context flutterweb=<Flutter Web 构建目录> 打包同源页面。
FROM runtime AS with-web
USER root
COPY --from=flutterweb / /opt/renojot/web/
# 当前部署使用 dart2js 构建，剔除运行时不加载的引擎变体与调试符号并预压缩静态资源。
RUN set -eu; \
    cd /opt/renojot/web; \
    rm -rf canvaskit/webparagraph canvaskit/skwasm* canvaskit/wimp* flutter.js.map; \
    find canvaskit -name '*.symbols' -delete; \
    find . -type f \( -name '*.js' -o -name '*.wasm' -o -name '*.html' -o -name '*.json' -o -name '*.frag' -o -name '*.ttf' -o -name 'NOTICES' \) -size +1k -exec gzip -9 -n -k {} \;
USER 10001:10001
ENV RENOJOT_WEB_DIR=/opt/renojot/web

# 默认构建保留独立 API 镜像。
FROM runtime AS server
