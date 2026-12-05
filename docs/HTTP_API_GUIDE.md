# RealtimeImplementation API Developer Guide

This document is a handoff reference for developers writing clients or extending this Furhat skill. It describes the API the project implements today, including request formats, responses, limits, runtime behavior, and project setup.

## 1. What this project is

The project is a Kotlin Furhat skill that runs an HTTP server on port `8765`. Clients send HTTP requests to the skill, which queues work and executes robot actions through the Furhat dialog flow.

The routes borrow concepts from Furhat's Realtime API, but this server is not the original Realtime API. It does not speak the WebSocket event protocol and does not implement all Realtime API events or options. Treat the routes and behavior in this document as the contract for clients of this project.

The service binds to `0.0.0.0`, so it can be reached from other machines that can access the robot/SDK host. The default local base URL is:

```text
http://127.0.0.1:8765
```

Replace `127.0.0.1` with the robot or SDK host name/IP when calling from another machine.

## 2. Authentication and common behavior

All routes except `GET /health` require this header:

```http
Authorization: Bearer admin
```

The current key is hard-coded as `API_KEY` in `src/main/kotlin/furhatos/app/realtimeimplementation/main.kt`. Clients must use the configured value. Do not send the key as a query parameter.

The server supports CORS with origin `*`, methods `GET`, `POST`, and `OPTIONS`, and headers `Authorization` and `Content-Type`. `OPTIONS` is accepted for route preflight.

All JSON responses use UTF-8 and include `Cache-Control: no-store`. Most accepted control requests return `202 Accepted` with:

```json
{"accepted":true}
```

For queued operations, `202` means the server accepted the command. It is not a completion event and does not guarantee that the robot finished the action.

## 3. Endpoints

### `GET /health`

Unauthenticated process health check.

Successful response (`200`):

```json
{"ok":true}
```

Only `GET` and `OPTIONS` are allowed. Other methods return `405`.

### `GET /debug`

Returns recent diagnostics as plain text. Requires authentication.

Example:

```powershell
Invoke-RestMethod -Uri 'http://127.0.0.1:8765/debug' -Headers @{ Authorization = 'Bearer admin' }
```

The response includes flow-started state, active listen request ID, queue sizes, and up to 150 recent timestamped events. This is intended for development and troubleshooting; event messages can contain spoken text.

### `POST /speak`

Queues text for Furhat to say. Send the text itself as the UTF-8 request body, not JSON. The server trims surrounding whitespace and rejects blank text.

```http
POST /speak HTTP/1.1
Authorization: Bearer admin
Content-Type: text/plain; charset=utf-8

Hello, I am Furhat.
```

PowerShell example:

```powershell
$headers = @{ Authorization = 'Bearer admin' }
Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:8765/speak' -Headers $headers -ContentType 'text/plain; charset=utf-8' -Body 'Hello, I am Furhat.'
```

Successful response (`202`): `{"accepted":true}`.

Limits and errors:

| Status | Meaning |
|---|---|
| `400` | Body is blank/whitespace |
| `401` | Missing or incorrect bearer token |
| `413` | Request text exceeds 4,096 bytes |
| `429` | Speech queue is full (capacity 100) |

Speech is dispatched from the dialog flow. The flow checks the queue every 100 ms and passes each queued item to `furhat.say()`.

### `POST /speak/stop`

Stops current Furhat speech and clears all speech text still queued in the service. No parameters or request body are needed.

```powershell
Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:8765/speak/stop' -Headers $headers
```

Successful response (`202`): `{"accepted":true}`. The stop action is queued for execution in the Furhat flow.

### `POST /listen`

Starts a single listen operation, waits for it to finish, and returns recognized text. This route is synchronous from the HTTP client's perspective. It returns recognized text, not microphone audio.

Optional query parameter:

| Name | Type | Default | Valid range | Meaning |
|---|---|---:|---:|---|
| `timeoutMs` | integer | `10000` | `1000`–`30000` | Silence/no-response timeout passed to Furhat |

Example:

```powershell
$result = Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:8765/listen?timeoutMs=8000' -Headers $headers
$result
```

Recognized response (`200`):

```json
{"recognized":true,"text":"What time is it?"}
```

No speech recognized (`200`):

```json
{"recognized":false,"text":null}
```

Only one listen request may be active or queued at a time. The skill uses a fixed maximum-speech timeout of 15 seconds. The HTTP wait allows the requested timeout, maximum speech duration, and an additional 10 seconds for completion.

| Status | Meaning |
|---|---|
| `400` | `timeoutMs` is not an integer in the allowed range |
| `401` | Missing or incorrect bearer token |
| `409` | A listen operation already owns the single-listener slot |
| `502` | Speech recognition failed; response includes `requestId` |
| `503` | Listen queue unavailable or HTTP wait interrupted |
| `504` | HTTP wait expired before the dialog flow completed; response includes `requestId` |

The listening lifecycle is handled by Furhat response callbacks. Interim recognition is logged in `/debug` but is not streamed to the HTTP client. The final callback returns the trimmed recognized text. A no-response callback returns the `recognized:false` response.

### `POST /listen/stop`

Asks Furhat to stop the active listening operation. No parameters or request body are needed.

```powershell
Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:8765/listen/stop' -Headers $headers
```

Successful response (`202`): `{"accepted":true}`. The stop command is queued; the request does not wait for the current `/listen` HTTP call to return.

### `POST /voice/config`

Selects a voice by name. Pass the `name` as a URL query parameter. The name must be nonblank.

```powershell
Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:8765/voice/config?name=Brian' -Headers $headers
```

Successful response (`202`): `{"accepted":true}`. Missing or blank `name` returns `400`. The route delegates voice resolution and availability to the Furhat Kotlin SDK; a `202` response only confirms that the command was enqueued.

### `POST /face/config`

Sets the face character, visibility, or both. Supply URL query parameters:

| Name | Type | Required | Meaning |
|---|---|---|---|
| `character` | string | One of `character` or `visibility` is required | Character name passed to Furhat |
| `visibility` | `true` or `false` | One of `character` or `visibility` is required | Show or hide the face |

Example setting both:

```powershell
Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:8765/face/config?character=Isabel&visibility=true' -Headers $headers
```

Successful response (`202`): `{"accepted":true}`. If neither parameter is valid/provided, the route returns `400`. A character string is passed to the Furhat SDK; the server does not check the available character list before accepting the command.

### `POST /face/reset`

Stops current gestures and sets face visibility to `true`:

```powershell
Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:8765/face/reset' -Headers $headers
```

Successful response (`202`): `{"accepted":true}`. This does not restore a saved character or facial-parameter snapshot.

## 4. Common error responses

Errors are JSON objects with an `error` string. Examples:

```json
{"error":"Unauthorized"}
```

```json
{"error":"Use POST"}
```

Routes set an `Allow` header when a method is unsupported. Except for `/health`, the server checks authentication before performing protected work.

## 5. Client examples

### Python standard library

```python
import urllib.request

base = "http://127.0.0.1:8765"
headers = {"Authorization": "Bearer admin"}

# Queue speech (raw UTF-8 body)
request = urllib.request.Request(
    base + "/speak",
    data="Hello from Python".encode("utf-8"),
    headers={**headers, "Content-Type": "text/plain; charset=utf-8"},
    method="POST",
)
with urllib.request.urlopen(request) as response:
    print(response.status, response.read().decode("utf-8"))

# Listen and read the JSON result
request = urllib.request.Request(
    base + "/listen?timeoutMs=8000", data=b"", headers=headers, method="POST"
)
with urllib.request.urlopen(request) as response:
    print(response.read().decode("utf-8"))
```

## 6. Running and developing the project

### Requirements

- JDK compatible with the project's Java 8 bytecode target
- Gradle wrapper (the wrapper downloads Gradle 6.9.4 on first run)
- Furhat SDK/runtime with microphone, speaker, and speech recognizer configured

The project uses Kotlin JVM plugin `1.8.21` and `com.furhatrobotics.furhatos:furhat-commons:2.8.4`.

### Build

Compile the Kotlin skill:

```powershell
./gradlew.bat compileKotlin
```

Package the skill artifact:

```powershell
./gradlew.bat shadowJar
```

The generated `.skill` artifact can be started from the Furhat SDK launcher or deployed to a robot using the normal skill workflow.

## 7. Runtime design and extension notes

- The embedded JDK `HttpServer` runs HTTP handlers on a four-thread executor.
- Speech is stored in a bounded queue of 100 strings. Listening has one queue slot and one semaphore-protected active request.
- Voice, face, and stop controls are placed on a concurrent command queue and drained by the Furhat dialog flow. Call Furhat methods only from that flow.
- The main flow polls work every 100 ms. While speech is queued, it prioritizes speech before dispatching a queued listen request.
- Listen operations transition into a dedicated dialog state and complete their `CompletableFuture` from Furhat response callbacks.
- The diagnostics buffer stores at most 150 events. Events are also written to the normal skill log.
- Control parameters use URL query strings. `/speak` is the exception and accepts raw plain text. `/listen` has no request body.
- The HTTP service currently has no configurable port, configurable API key, TLS, WebSocket transport, voice/face status routes, streaming speech/audio, event subscriptions, arbitrary face parameter setting, head-pose control, gesture-start endpoint, or user/attention endpoints.

When adding a route, preserve method checks, CORS preflight handling, bearer authentication, bounded input handling, and the rule that robot operations execute on the dialog flow. Update this guide with each new public route.
