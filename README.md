# Vision OCR 1.0.1

Non-jailbroken iOS 16+ SwiftUI OCR server. Default port 53721. Start resets count; Stop cancels connections and resets count. The displayed URL is the web UI; append /ocr for the API. Keep the app foregrounded; auto-lock is disabled while running. iOS does not guarantee background HTTP service. No artificial location keepalive or location collection is included.

## GitHub Actions
Upload all contents of this directory (including hidden .github) to a GitHub repository. Actions > Build iOS IPA > Run workflow. XcodeGen generates the Xcode project from project.yml. Download VisionOCR-unsigned artifact and extract VisionOCR.ipa. Sign with your own provisioning/signing tool before installing. No Apple signing credentials are included.

## Usage
Start the app, allow local network access, connect PC to same Wi-Fi, open displayed URL. Upload an image, run OCR, copy or download JSON. API accepts raw image bytes (not multipart). Maximum 20 MiB, 30 megapixels. Eight concurrent connections, serialized OCR. No authentication or TLS; use only on trusted isolated LAN or VPN; do not port-forward to public internet. No image persistence.

```python
import requests
with open('test.png','rb') as f:
    r=requests.post('http://IPHONE_IP:53721/ocr',data=f,headers={'Content-Type':'image/png'},timeout=90)
print(r.json())
```

GET /status, GET /version. OCR items retain text, confidence, x/y center and left/top/right/bottom in oriented image pixels. Korean and English, accurate revision 3, CPU then automatic fallback. Jailbreak-specific pixel-buffer/padding diagnostics are not replicated. Count includes accepted image requests even if recognition fails. Build and device testing must be performed on GitHub/macOS and iPhone; Linux syntax checking is not an iOS build.

## Language selection (1.0.1)
GET /languages returns device-supported languages for accurate revision 3. POST /ocr defaults to ko-KR,en-US; use ?lang=ja-JP or ?lang=ko-KR,en-US for explicit ordered languages, or ?lang=auto for automatic detection with all supported languages as candidates. Unsupported codes return HTTP 400. The languages field lists configured candidates, not detected languages. The web UI fetches supported languages and supports multiple selection. Language correction remains disabled as in 1.0.0.
