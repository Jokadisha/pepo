FROM python:3.12-slim
WORKDIR /srv
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt && useradd --create-home mpepo
COPY app ./app
# Archives extracted under umask 077 can contain owner-only source files.
RUN chmod -R u=rwX,go=rX /srv/app
USER mpepo
ENV MPEPO_STORE=firebase PYTHONDONTWRITEBYTECODE=1
EXPOSE 8000
CMD ["python","-m","uvicorn","app.main:app","--host","0.0.0.0","--port","8000"]
