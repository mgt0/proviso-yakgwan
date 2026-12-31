# 파이썬 서버. 앱 화면은 Firebase 호스팅에 있다(deploy.cmd). 저장소 맨 위에서: docker build -t proviso .
FROM python:3.11-slim
# 글꼴이 없는 PDF의 한글을 그릴 때 쓴다
RUN apt-get update && apt-get install -y --no-install-recommends fonts-nanum && rm -rf /var/lib/apt/lists/*
WORKDIR /srv/kkeutgap
COPY kkeutgap/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY kkeutgap/ .
RUN useradd proviso && mkdir /data && chown proviso /data
USER proviso
ENV DB_PATH=/data/proviso.db PORT=8000
CMD ["sh", "-c", "exec python -m uvicorn app:app --host 0.0.0.0 --port $PORT --no-access-log"]
