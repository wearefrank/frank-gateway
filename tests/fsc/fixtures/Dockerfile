FROM python:3.12-alpine

RUN apk add --no-cache openssl && \
    openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
      -subj "/CN=fixtures" -keyout /tmp/server.key -out /tmp/server.crt

COPY tests/fsc/fixtures/server.py /app/server.py
CMD ["python", "-u", "/app/server.py"]
