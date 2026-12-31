# Takes the program feedback_service/build-server.sh compiled on the Mac.
FROM debian:bookworm-slim
COPY build/bundle /app
# The ids the files in the volume have belonged to since the service's first
# image.
RUN mkdir /data && chown 1000:1000 /data
USER 1000:1000
EXPOSE 3005
CMD ["/app/bin/feedback_service"]
