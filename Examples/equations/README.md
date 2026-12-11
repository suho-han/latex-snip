# 실논문 수식 예시 (Zotero 라이브러리에서 추출)

Zotero에 저장된 실제 논문 PDF에서 **디스플레이 수식 영역만** 잘라낸 예시입니다. 온디바이스 모델(Apple FoundationModels)로 인식한 결과를 그대로 적었습니다.

- 추출: `xcrun swift scripts/extract-equations.swift <out-dir> <pdf>...`
  (페이지를 200 DPI로 래스터화 → Vision OCR로 수식 조각 검출 → 세로로 인접한 조각 병합 → 본문 대비 들여쓰기/중앙 정렬로 디스플레이 수식 판별 → 크롭)
- 측정: `LaTeXSnip --recognize <png> --backend applemodel`
- 미리보기 렌더: `LaTeXSnip --render out.png --latex "<latex>"` — 10개 전부 `unknown` 경고 없이 렌더됩니다.

| 이미지 | 출처 | 정답 LaTeX | 인식 결과 | 판정 |
|---|---|---|---|---|
| `nonlocal-nonlocal-block.png` | Wang et al., Non-local Neural Networks (CVPR 2018) | `\mathbf{y}_i = \frac{1}{\mathcal{C}(\mathbf{x})}\sum_{\forall j} f(\mathbf{x}_i,\mathbf{x}_j) g(\mathbf{x}_j).` | `\mathbf{y} _ { i } = \frac { 1 } { C ( \mathbf{x} ) } \sum _ { \forall j } f ( \mathbf{x} _ { i } , \mathbf{x} _ { j } ) g ( \mathbf{x} _ { j } ) .` | 부분 일치(1회 표본) — `\mathcal{C}`→`C`. 재측정 9회 중 8회 `\mathcal{C}` (분산) |
| `nonlocal-dot-product.png` | Wang et al., Non-local Neural Networks (CVPR 2018) | `f(\mathbf{x}_i,\mathbf{x}_j) = \theta(\mathbf{x}_i)^{T}\phi(\mathbf{x}_j).` | `f ( \mathbf{x} _ { i } , \mathbf{x} _ { j } ) = \theta ( \mathbf{x} _ { i } ) ^ { T } \phi ( \mathbf{x} _ { j } ) .` | 일치 |
| `nonlocal-gaussian.png` | Wang et al., Non-local Neural Networks (CVPR 2018) | `f(\mathbf{x}_i,\mathbf{x}_j) = e^{\theta(\mathbf{x}_i)^{T}\phi(\mathbf{x}_j)}.` | `f ( \mathbf{x} _ { i } , \mathbf{x} _ { j } ) = e ^ { \theta ( \mathbf{x} _ { i } ) ^ { T } \phi ( \mathbf{x} _ { j } ) } .` | 일치 |
| `nonlocal-concat-relu.png` | Wang et al., Non-local Neural Networks (CVPR 2018) | `f(\mathbf{x}_i,\mathbf{x}_j) = \mathrm{ReLU}(\mathbf{w}_f^{T}[\theta(\mathbf{x}_i),\phi(\mathbf{x}_j)]).` | `f ( \mathbf{x} _ { i } , \mathbf{x} _ { j } ) = \operatorname{ReLU} ( \mathbf{w} _ { f } ^ { T } [ \theta ( \mathbf{x} _ { i } ) , \phi ( \mathbf{x} _ { j } ) ] ) .` | 일치 (`\mathrm{ReLU}` ≡ `\operatorname{ReLU}`) |
| `diffusion-beta-schedule.png` | Amit et al., SegDiff (AISTATS 2022) | `\alpha_t = 1-\beta_t,\ \bar{\alpha}_t = \prod_{s=0}^{t}\alpha_s.` | `\alpha _ { t } = 1 - \beta _ { t } , \bar { \alpha } _ { t } = \prod _ { s = 0 } ^ { t } \alpha _ { s } .` | 일치 |
| `diffusion-forward-product.png` | Amit et al., SegDiff (AISTATS 2022) | `q(x_{1:T}\vert x_0) = \prod_{t=1}^{T} q(x_t\mid x_{t-1}),` | `q ( x _ { 1 : T } \vert x _ { 0 } ) = \prod _ { t = 1 } ^ { T } q ( x _ { t } \vert x _ { t - 1 } ) ,` | 일치 |
| `diffusion-step.png` | Amit et al., SegDiff (AISTATS 2022) | `q(x_t\mid x_{t-1}) = N(x_t;\sqrt{1-\beta_t}\,x_{t-1},\ \beta_t I_{n\times n}),\ (2)` | `q ( x _ { t } \vert x _ { t - 1 } ) = N ( x _ { t } ; \sqrt { 1 - \beta _ { t } x _ { t - 1 } } , \beta _ { t } I _ { n \times n } ) , \quad ( 2 )` | **자동 교정됨** — 1차 인식은 `\sqrt{1-\beta_t x_{t-1}}` 로 틀리지만 근호 막대 아래만 다시 읽어 `\sqrt{1-\beta_t}x_{t-1}` 로 고칩니다 (3/3회) |
| `diffusion-posterior.png` | Amit et al., SegDiff (AISTATS 2022) | `q(x_t\vert x_0) = N(x_t;\sqrt{\bar{\alpha}_t}\,x_0,\ (1-\bar{\alpha}_t)I_{n\times n}),` | `q ( x _ { t } \vert x _ { 0 } ) = N ( x _ { t } ; \sqrt { \bar { \alpha } _ { t } } x _ { 0 } , ( 1 - \bar { \alpha } _ { t } ) I _ { n \times n } ) ,` | 일치 |
| `serpmamba-sigmoid-attention.png` | Wang et al., Serp-Mamba (2025) | `2행 시스템: V_{v-dri}(i)=\sum_{j=1}^{L_{ve}}\frac{\exp(V_{am}(i)^{T}\cdot V_{ve}(j))}{\sum_{k=1}^{L_{ve}}\exp(V_{am}(i)^{T}\cdot V_{ve}(k))}, 같은 형태의 V_{b-dri}` | `\left\{ \begin{array} { r l } & { V _ { v - d r i } ( i ) = \sum _ { j = 1 } ^ { L _ { v e } } \frac { \exp \left( V _ { a m } ( i ) ^ { T } \cdot V _ { v e } ( j ) \right) } { \sum _ { k = 1 } ^ { L _ { v e } } \exp \left( V _ { a m } ( i ) ^ { T } \cdot V _ { v e } ( k ) \right) } . } \\ & { V _ { b - d r i } ( i ) = \sum _ { j = 1 } ^ { L _ { b a } } \frac { \exp \left( V _ { a m } ( i ) ^ { T } \cdot V _ { b a } ( j ) \right) } { \sum _ { k = 1 } ^ { L _ { b a } } \exp \left( V _ { a m } ( i ) ^ { T } \cdot V _ { b a } ( k ) \right) } . } \end{array} \right.` | 일치 (중첩 합·분수·위첨자 한계까지) |
| `serpmamba-center-sets.png` | Wang et al., Serp-Mamba (2025) | `3행 시스템: C_{ba}=\{(i,j)\mid F_{cp}^{avg}(i,j)<T_{ba}\}, C_{am}, C_{ve} (\left\{\begin{array}{rl} 형태)` | `\left\{ \begin{array} { r l } & { C _ { b a } = \{ ( i , j ) \mid F _ { c p } ^ { a v g } \, ( i , j ) < T _ { b a } \} } \\ & { C _ { a m } = \{ ( i , j ) \mid T _ { b a } < F _ { c p } ^ { a v g } \, ( i , j ) < T _ { v e } \} } \\ & { C _ { v e } = \{ ( i , j ) \mid F _ { c p } ^ { a v g } \, ( i , j ) > T _ { v e } \} \, , } \end{array} \right.` | 일치 |

## 정리

- 1회 표본 채점으로 **8개 완전 일치**, 1개 토큰 누락, 1개 실제 오류(근호 범위).
- `diffusion-step` 의 근호 범위 오류는 `RadicalDetector` + `RadicalFixer` 로 자동 교정됩니다(README "근호 범위 자동 교정").
- 재측정 결과 두 불일치의 성격은 다릅니다: `\mathcal{C}` 누락은 **분산**(9회 중 8회 정답), 근호 범위는 **체계적**(5/5 동일 오류, codex는 정답).
- 가장 어려운 두 개(2행 attention 시스템, 3행 집합 정의)도 `\left\{ \begin{array}...` 구조까지 그대로 복원했습니다.
- 알려진 약점: `\sqrt{1-\beta_t}\,x_{t-1}` 같은 "근호 밖" 인수를 근호 안으로 넣는 실수가 드물게 납니다. 보정 기호(`\mathcal`, `\mathbb`) 손실은 이제 **한 줄 수식이면 그림에서 되살립니다**(`StyleRepair`: 글리프 260개 원형 분류 + 읽기 토큰 정렬, README 「그림으로 되살리는 스타일」). 위 `nonlocal-nonlocal-block` 은 분수·합이 섞인 여러 층 수식이라 정렬이 성립하지 않아 여전히 `C` 로 남습니다 — 같은 이유로 스타일을 **추측해 넣지 않습니다**.
