FROM python:3.13-slim
WORKDIR /app
COPY app.py page.html ./
USER 10001
EXPOSE 8080
CMD ["python", "-u", "app.py"]
