FROM alpine:3.20

RUN apk add --no-cache \
    lua5.1 \
    lua5.1-dev \
    luajit \
    luarocks \
    gcc \
    musl-dev \
    pcre-dev \
    make

RUN luarocks-5.1 install busted && \
    luarocks-5.1 install jsonschema 0.9.13-0

WORKDIR /frank-gateway

CMD ["busted", "tests"]
