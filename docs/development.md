# LaTeXSnip — 개발

파일 구조, 개발 명령, 회귀 게이트.

## 구조

<details>
<summary>파일 목록 (Sources 54 · 테스트 29 · scripts 19)</summary>

    Sources/LaTeXSnip/        54개 파일
      main.swift              CLI 진입점 + 앱 부트스트랩 + --help
      AppBootstrap.swift      메뉴 막대 아이콘, 메뉴 상태 모델, 권한 안내
      Brand.swift             자체 UI 토큰(색·타이포·패널·아이콘) + 카드/구분선
      BrandControls.swift     커스텀 컨트롤(토글·세그먼트·필드·팝업·버튼·키캡)
      StatusMenu.swift        자체 드롭다운 패널(행·호버·키보드·서브패널)
      SelectionOverlay.swift  화면별 오버레이 창 + 2-click 러버밴드
      SelectionActionBar.swift ✅ 변환 / 🔄 다시 선택 / ❌ 취소 바
      PreviewPanel.swift      복사 후 렌더 미리보기 패널
      SnipQueue.swift         캡처를 받아 두고 한 번에 하나씩 변환하는 대기열
      SnipListPanel.swift     이어서 캡처한 수식 목록 패널
      SnipController.swift    한 번의 캡처 오케스트레이션 + HUD
      SnipPipeline.swift      크롭→인식 공용 경로 (앱과 --simulate-snip 이 같은 코드)
      Geometry.swift          포인트↔픽셀 변환 (순수 함수, 테스트 대상)
      Capture.swift           ScreenCaptureKit 캡처, PNG 인코딩/크롭
      Clipboard.swift         일반 페이스트보드 쓰기를 한 곳에서 (되읽어 확인)
      HotKey.swift            Carbon 전역 단축키
      HUD.swift               상태 버블
      Recognizer.swift        applemodel / codex / openai(Custom API) 백엔드 + pix2text 연결
      CodexLogin.swift        Codex 로그인 상태 확인 + 터미널에서 codex login 실행
      Pix2TextModelStore.swift Pix2Text 모델·ONNX Runtime 내려받기와 검증
      Pix2TextRecognizer.swift Pix2Text MFR 1.5 기기 내 추론
      AppleModelStatus.swift  Apple Intelligence 가용성 판정 + 안내 문구
      AsyncDeadline.swift     모델 호출 데드라인
      Warmup.swift            시작할 때 모델 미리 데우기
      LatexSanitizer.swift    모델 출력 정리 + 유니코드 폴백 (순수 함수)
      Settings.swift          UserDefaults 설정 + CLI 오버라이드
      SettingsWindow.swift    설정 창(자체 크롬 + 카드 레이아웃) + 단축키 레코더
      RecognitionDemos.swift  설정 창 예시 카드의 실측값
      MorphFormulaView.swift  두 판독 사이를 제자리에서 바꾸는 모프 뷰
      FirstRunGuideWindow.swift 첫 실행 안내(비모달 창)
      PermissionDragPanel.swift 화면 기록 권한을 켤 때 시스템 설정 옆 도우미 창
      Diagnostics.swift       cdhash/designated requirement 진단
      Log.swift               ~/Library/Logs/LaTeXSnip.log 파일 로거
      SelfTest.swift          --selftest
      ImageInk.swift          잉크 비율·이진화 극성 (빈 크롭 게이트)
      BoldInk.swift           글리프별 획 두께 측정
      BoldWrap.swift          획 두께로 \mathbf 복구 + 대소문자 판정
      UprightInk.swift        글자 기울기로 미분 d 의 \mathrm 복구
      AccentInk.swift         읽기가 주장한 악센트를 그림과 대조
      AccentAdd.swift         그림에만 있는 악센트를 되살림
      DelimiterInk.swift      그림에 없는 세로 막대(\left|…\right|) 제거
      RadicalDetector.swift   근호 막대 탐지
      RadicalFixer.swift      두 인식을 경계 기준으로 비교해 근호 범위 교정
      FractionRemedy.swift    중첩 분수 재조립
      ScriptTail.swift        첨자 재읽기 (중첩 위첨자 복구 · 꼬리 방향 교정)
      ReadAgreement.swift     반전 이미지 2차 읽기 비교
      StyleRepair.swift       읽기에서 잃은 \mathcal · \mathbb 스타일 복원
      GlyphStyle.swift        글리프 잉크 격자 + 스타일 원형 260개(26KB)
      MiniLatex.swift         미니 LaTeX 파서 (frac/sqrt/script/matrix/기호)
      MiniLatexRenderer.swift 미니 LaTeX → CGImage 레이아웃/렌더
      Updater.swift           릴리스 피드 조회 + 다섯 state 판정 (Updater, UpdateMath)
      ReleaseFeed.swift       릴리스 버전 파싱 + API/Atom 피드
      ReleaseInstaller.swift  zip 내려받기 → 서명·버전·체크섬 검증 → 번들 교체
      UpdateScheduler.swift   주기 확인 타이머 + 자동 업데이트 정책
    Sources/COnnxRuntime/     C 타깃: ONNX Runtime 헤더 + 실행 중에 라이브러리를 여는 shim
    Tests/LaTeXSnipTests/     29개 파일 · 291개 테스트 (5개는 로컬 코퍼스 PNG 나 `LATEXSNIP_MODEL_DIR` 의 모델이 있을 때만)
    scripts/                  build-app.sh, install.sh, release.sh, next-version.sh, publish-release.sh, regress.sh + regress.py + regress-baseline.json,
                              cask-verify.sh, make-icon.sh, make-icon.swift, make-demo-gif.swift,
                              extract-equations.swift, formula-benchmark.py, frac-benchmark.py,
                              script-benchmark.py, style-benchmark.py, sqrt-benchmark.py, glyph-style-train.py
    packaging/                cask 템플릿
    docs/                     install · updates · usage · cli · development · reference (+ 각 .en.md), images/ (스크린샷)

</details>

## 개발

    /usr/bin/xcrun swift test       # 291개
    ./scripts/build-app.sh && ./scripts/install.sh
    ./scripts/release.sh auto       # 빌드 → 초안 → GitHub 승인 후 공개
    ./scripts/regress.sh [--update] # 회귀 게이트(설치본으로 고정 코퍼스 실행)
    LaTeXSnip --update-check        # 설치본 vs 최신 릴리스
