FROM node:20-alpine
WORKDIR /app
COPY package.json server.mjs feedback_store.mjs feedback_status.mjs design_first.mjs route_question.mjs conversation.mjs question_board.mjs session_progress.mjs ./
RUN mkdir /data && chown node:node /data
USER node
EXPOSE 3005
CMD ["node", "server.mjs"]
