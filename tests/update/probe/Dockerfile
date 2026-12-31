# The app of the bench: a page with a database behind it. One small image for every version, they differ in /version.
FROM alpine:3.21@sha256:bc21487101ae47172509130ee1092cc273a831968d64b617776d1f69c81e42ab
RUN apk add --no-cache -q sqlite busybox-extras
COPY run.sh /run.sh
COPY index.cgi /www/cgi-bin/index.cgi
RUN chmod 755 /www/cgi-bin/index.cgi
ARG VERSION
RUN echo "$VERSION" >/version
LABEL org.opencontainers.image.version=$VERSION
EXPOSE 8080
CMD ["sh", "/run.sh"]
