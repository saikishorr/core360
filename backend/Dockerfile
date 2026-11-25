# syntax=docker/dockerfile:1
FROM mcr.microsoft.com/dotnet/sdk:9.0 AS build
WORKDIR /src
COPY Core360.sln ./
COPY src/Core360.Domain/Core360.Domain.csproj src/Core360.Domain/
COPY src/Core360.Application/Core360.Application.csproj src/Core360.Application/
COPY src/Core360.Infrastructure/Core360.Infrastructure.csproj src/Core360.Infrastructure/
COPY src/Core360.Api/Core360.Api.csproj src/Core360.Api/
RUN dotnet restore src/Core360.Api/Core360.Api.csproj
COPY src/ src/
RUN dotnet publish src/Core360.Api/Core360.Api.csproj -c Release -o /app --no-restore /p:UseAppHost=false

FROM mcr.microsoft.com/dotnet/aspnet:9.0 AS runtime
WORKDIR /app
ENV ASPNETCORE_URLS=http://+:8080 \
    ASPNETCORE_ENVIRONMENT=Production \
    DOTNET_RUNNING_IN_CONTAINER=true
COPY --from=build /app .
# Document storage (mounted as a volume in docker-compose), writable by the non-root app user.
RUN mkdir -p /app/data/blobs && chown -R $APP_UID /app/data
# Run as the non-root user shipped with the .NET images.
USER $APP_UID
EXPOSE 8080
ENTRYPOINT ["dotnet", "Core360.Api.dll"]
