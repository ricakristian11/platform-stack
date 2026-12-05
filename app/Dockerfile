# syntax=docker/dockerfile:1

# ---- build: compile a static binary and run the tests ----
FROM golang:1.27-alpine AS build
WORKDIR /src

COPY go.mod ./
RUN go mod download

COPY . .
ARG VERSION=dev
RUN go vet ./... \
 && go test ./... \
 && CGO_ENABLED=0 go build -trimpath -ldflags "-s -w -X main.version=${VERSION}" -o /out/hbsvc .

# ---- run: no shell, no package manager, not root ----
FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /out/hbsvc /hbsvc

USER 65532:65532
ENV PORT=8080
EXPOSE 8080
ENTRYPOINT ["/hbsvc"]
