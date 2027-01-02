FROM nginx:alpine
# Browsers only start the game on localhost or HTTPS, so other devices need TLS.
ARG LAN_HOST=localhost
RUN apk add --no-cache openssl \
 && openssl req -x509 -nodes -newkey rsa:2048 -days 825 -subj "/CN=$LAN_HOST" \
    -addext "subjectAltName=DNS:localhost,IP:127.0.0.1,$(echo "$LAN_HOST" | grep -qE '^[0-9.]+$' && echo IP || echo DNS):$LAN_HOST" \
    -keyout /etc/nginx/game.key -out /etc/nginx/game.crt
COPY nginx.conf /etc/nginx/conf.d/default.conf
