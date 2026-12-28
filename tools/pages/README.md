# GitHub Pages 배포 최적화

기존 Quarto 및 BabelQuarto 작업 방식은 유지한다. 기본 배포는 저장소에 있는
`_site/`를 사용하고 수동 빌드는 먼저 `Rscript tools/build_site.R`를 실행한다.
두 워크플로 모두 최적화된 `_pages/`만 게시한다.

## 로컬 확인

저장소 루트에서 Node.js 22와 Python 3을 사용한다. 기존 `_pages/`가 있으면
먼저 다른 이름으로 옮긴다. 최적화 스크립트는 기존 폴더를 덮어쓰지 않는다.

```sh
npm ci --prefix tools/pages
node tools/pages/optimize.mjs
python3 tools/pages/verify.py
python3 -m http.server --directory _pages 8000
```

배포용 파일과 설치된 패키지는 Git에서 제외된다. 최적화 결과는 실행 로그에
MiB 단위로 표시한다. 1,000,000,000바이트를 초과하면 배포를 중단한다.

## 적용 범위

- 영문 루트와 한글 `/ko/`의 HTML 경로와 언어 전환 링크를 유지한다.
- 양쪽에 같은 경로로 존재하고 내용이 일치하는 미디어만 공유한다.
- 큰 PNG와 GIF는 WebP로 변환해 더 작은 경우에 사용한다. GIF는 재생 시간과
  반복 설정도 비교한다. 본문 해상도는 유지하고 목록에는 별도 썸네일을 사용한다.
- `contents/files/`의 다운로드 주소는 유지한다. 본문에서 표시하는 미디어의
  배포 URL은 바뀔 수 있으므로 고정 다운로드 주소가 필요하면 이 폴더에 둔다.
- 자산 경로는 렌더링된 HTML의 src, href, poster, content 속성에서 수집한다.
  JavaScript나 CSS에서 직접 요청하는 자산은 경로 변경에 주의한다.
- 검증 단계에서 언어 전환 링크 변경, 누락된 로컬 미디어, 데모 및 언어별
  대체 페이지 링크를 확인한다.
