# The app of the bench: a page with a database behind it. One small image for every version, they differ in /version.
# root is put there by tests/update/Dockerfile.
FROM scratch
COPY root /
COPY run.sh /run.sh
COPY index.cgi /www/cgi-bin/index.cgi
RUN chmod 755 /www/cgi-bin/index.cgi
ARG VERSION
RUN echo "$VERSION" >/version
LABEL org.opencontainers.image.version=$VERSION
EXPOSE 8080
CMD ["sh", "/run.sh"]
