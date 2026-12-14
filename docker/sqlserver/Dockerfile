# Service "sqlserver" trên Railway: SQL Server + tự init database VDU lần đầu
FROM mcr.microsoft.com/mssql/server:2022-latest
USER root
COPY sql /sql
COPY docker/sqlserver/entrypoint.sh /entrypoint.sh
RUN sed -i 's/\r$//' /entrypoint.sh && chmod +x /entrypoint.sh
ENV ACCEPT_EULA=Y MSSQL_PID=Express MSSQL_MEMORY_LIMIT_MB=1536
EXPOSE 1433
ENTRYPOINT ["/entrypoint.sh"]
