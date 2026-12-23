FROM nginxinc/nginx-unprivileged:1.31.7-alpine3.24@sha256:b5047b9b76845eac124358373c6852377c52e4b05834a47647e955dd91cb8f1e

COPY --chown=101:101 nginx.conf /etc/nginx/nginx.conf
COPY --chown=101:101 web/ /usr/share/nginx/html/

USER 101:101
ENTRYPOINT ["nginx"]
CMD ["-g", "daemon off;"]
