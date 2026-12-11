FROM python:3.12.16-slim
WORKDIR /app
COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt
COPY server.py client_extras.py notif.py errorlog.py push_broadcast.py staffperms.py idempotency.py region_scope.py enmissing.py account.py market.py market_seed.py gsearch.py products.py product_orders.py provider_delivery.py shops.py shop_delivery.py cart.py shop_delivery_stats.py rx.py chat.py overview.py fcm.py lsocial.py bulk_import.py shop_bulk_import.py exchange.py setup_initial.py backup_restore.py admin_notifications.py community.py cart_rx.py cart_products.py retention.py backup_rotate.py region_cleanup.py ./
COPY core ./core
COPY domains ./domains
COPY static ./static
ENV HOST=0.0.0.0 PORT=8000 LAQINO_DB=/data/laqino.db LAQINO_UPLOADS=/data/uploads COMMUNITY_PRIVATE_DIR=/data/community_private
EXPOSE 8000
RUN useradd -m app && mkdir /data && chown app /data
# نعلن /data كمجلد بيانات: من غيره أي تشغيل بـdocker بدون mount صريح يفقد القاعدة والصور عند إعادة إنشاء الحاوية.
VOLUME /data
USER app
HEALTHCHECK --interval=30s --timeout=5s CMD python -c "import urllib.request;urllib.request.urlopen('http://127.0.0.1:8000/healthz')"
CMD ["python", "server.py"]
