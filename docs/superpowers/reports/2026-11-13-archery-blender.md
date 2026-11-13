# 활쏘기 Blender v2 최종 보고

`feat/archery-blender`에서 v1의 빈 지면과 어두운 배경을 보강했다. 가까운 풀밭과 둥근 자갈, 노을·별·달무리, 등불 빛, 이웃 사로 세 곳과 곡선 지붕 정자를 추가했다. 과녁 뒤는 나뭇결이 보이는 판자 방어벽으로 바꿨다. 현재 라운드의 거리만 바닥과 과녁 아래에 표시한다.

물리·점수·카메라·투영과 2D 활·머리글·게이지는 보존했다. 작업과 산출물은 이 워크트리에만 두었고 push·merge는 하지 않았다. [v1 보고와 검증 기록](2026-11-13-archery-blender-v1.md)을 따로 보존했다.

**전체 시험은 main에 합친 뒤 진행한다.**

## 달라진 화면

- 중앙 |x|≤1m는 다져진 흙길로 비웠다. 발자국 모양의 네모 메시를 없애고 부드러운 흙 얼룩과 다져진 결을 구웠다. 폭 6~16mm·최대 높이 8.5cm의 가는 잎 64,800장을 흙길 경계와 흰 선 바깥에 집중했다. 밑동은 어둡고 끝은 낮은 채도의 노을빛을 받는다. 크기가 다른 둥근 회갈색 자갈 405개는 작은 무리로 놓았다. 닳은 사로 선과 낮은 나무 발판은 유지했다.
- 과녁 옆 2D 깃대·천은 Blender 3D 깃발로 교체했다. 높이 약 2m의 깃대·받침과 최대 길이 0.66m의 `#F79F79` 계열 천을 `target.usdz`에 넣었다. 무풍·약풍·강풍(4m/s 이상) 각각 4자세를 저장하고 장면에는 천 하나만 붙여 메시를 바꾼다. 무풍과 동작 줄이기에서는 자세를 고정한다. 과녁과 함께 20·40·60m로 이동하며 바람자루·캡슐과 같은 방향을 가리킨다.
- 사로 지면은 여전히 0±5mm이며 덮개만 0.15m까지 허용한다. 실제 USD와 RealityKit 정점으로 높이 상한을 검사한다.
- 20·40·60m 바닥 숫자 중 현재 라운드 것만 켠다. 과녁 아래의 같은 거리 글자가 함께 이동하므로 1라운드에서 40m 표지가 두드러지던 문제가 사라졌다.
- 남색에서 남보라·장밋빛·호박빛으로 이어지는 노을을 산 뒤에 배치했다. 산은 먼 층일수록 옅고 푸르다. 매끈한 달과 투명 달무리, 별 140개를 더했다.
- 등불의 구운 조명에 낮은 대비의 빛 웅덩이를 더했다. 언덕 위 정자를 키우고 곡선 지붕·기둥·등롱을 만들었다. 이웃 사로는 |x|≥7m에 엇갈린 거리로 배치했다.
- 짚 몸통 옆면에 결속 줄을 더하고 나무 틀·볼트를 유지했다. 방어벽 판자 앞면은 기존 탄착 평면을 덮고 뒤판은 5cm 물려 겹침을 없앴다.

각 비교 그림은 위부터 **변경 전 → v1 → v2**다. 열은 **1R 조준·2R 조준·3R 조준·비행·과녁 탄착·지면 탄착** 순서다. 실제 게임 흐름을 실행했으므로 점수·바람은 실행마다 다를 수 있다.

![17 변경 전·v1·v2](archery-blender-v2/comparison-17.jpg)

![17e 변경 전·v1·v2](archery-blender-v2/comparison-17e.jpg)

원본 PNG는 `build/blender/captures/before/`, `v1/`, `v2/`에 있다. 모든 v2 그림은 흙길 텍스처까지 마감한 `v2-soil-review` 시험에서 가져왔다. 각 폴더에서 `archeryiphone17-` 또는 `archeryiphone17e-` 뒤에 `aim-1r`, `aim-2r`, `aim-3r`, `fix-flight`, `fix-impact-3r`, `fix-miss`를 붙이면 위 여섯 화면이다.

## 검증 결과

지정된 Archery iPhone 17 `67F240F0`·iPhone 17e `6617A6F9`, Xcode 27.1·iOS 26.5에서 전용 derivedData와 caffeinate를 사용했다. 아래 숫자는 매개변수별 실행을 포함한 기기별 시험 실행 수다.

| 검증 | iPhone 17 | iPhone 17e |
| --- | ---: | ---: |
| ArcheryScene·Drawing·AimSession·OnlineMatchArchery·Blender | 45 통과 | 45 통과 |
| SnakesBlenderTests·SnakesBlenderAssetTests | 22 통과 | 22 통과 |
| ArcheryUITests 전체와 디자인 캡처 | 14 통과 | 14 통과 |
| v2 관련 시험 묶음 | 81 통과, 실패 0 | 81 통과, 실패 0 |

깃발·그리기 시험은 기기마다 16회, 나머지 관련 단위·UI는 65회 통과했다. [깃발·그리기 결과](archery-blender-v2/v2-flag-unit-summary.json)와 [최종 단위·UI 결과](archery-blender-v2/v2-flag-final-summary.json)를 보관했다. 결과 묶음은 `build/blender/v2-flag-unit.xcresult`, `v2-flag-final.xcresult`다. 삭제한 2D 천 외곽선·화면 자리 시험은 3D 자세·방향·거리 이동·정지 시험으로 교체했고 VoiceOver 방향·세기 시험을 추가했다. 81회 실행은 시간 초과와 실패 없이 통과했다. 캡처 검토에서 흙길 결이 흐려 보여 512px 전용 반복 텍스처로 바꾼 뒤, 두 기기에서 자산·예산 단위 6회와 화면·녹화 5회를 다시 통과했다. [최종 텍스처·화면 재검증](archery-blender-v2/v2-soil-review-summary.json)은 `build/blender/v2-soil-review.xcresult`에 있다. 소리 설정은 바꾸지 않았다.

JSON 일치·네 축 표지·평평한 바닥·덮개 상한·과녁 면 앞 공간·화살 촉과 방향을 통과했다. 실제 정점에서 중앙 2m 비우기, 풀 높이 9cm·밑동 폭 2.5cm 이하, 가까운 흙길 경계의 풀 띠와 발자국 메시 제거를 확인했다. 새 자산 검사에서 천 12자세가 서로 다른지 확인했으며 앱 시험은 모든 라운드·바람 세기의 자세 전환과 움직이는 예산을 검사했다. 흙 전용 텍스처와 반복 UV 계약을 포함한 `test_archery.py` 4개 검사, 변경한 range·target의 `usdchecker`, 뱀주사위 `test_assets.py`, Python 문법과 변경 내역 검사를 통과했다.

뱀주사위 여섯 파일의 재생성 비교는 v1에서 노드별 USD 속성·연결·관계와 모든 PNG 바이트 일치를 확인했다. USD 저장 순서 차이는 구분해 기록했고 원래 자산을 복원했다. [비교 기록](archery-blender/snakes-rebuild-comparison.json)을 유지한다. v2에서는 공용 모듈과 뱀주사위 자산을 바꾸지 않았으며 뱀주사위 Blender 회귀와 `test_assets.py`를 다시 통과했다.

첫 v2 후보는 정적 삼각형이 12만을 넘어 예산 시험이 실패했다. 별과 중복 난간을 정리하고 풀 밀도를 조정해 목표 범위로 줄였다. 기대값이나 검사 한도를 완화하지 않았다.

## 예산과 계측

변경 전은 `0cbc5ac`의 실제 절차적 장면이다. v1·v2도 RealityKit이 읽은 메시·텍스처로 센다. 표의 v2 움직이는 수치는 최종 계측 장면의 점수 면과 거리 글자를 포함한다. 세 라운드 모두 예산 시험을 통과했다. 호출 수는 메시 파트 수로 보수적으로 세며 비활성 바닥 숫자도 포함한다. 깃발의 원본 12자세는 보관용이며 장면에서 제거한 뒤 천 한 장으로 교체하므로 실제 장면의 한 자세를 센다. 원본의 모든 자세는 면 수·단일 호출이 같음을 검사하고 텍스처 저장량에는 전부 포함했다.

| 항목 | 변경 전 | v1 | v2 | 한도 |
| --- | ---: | ---: | ---: | ---: |
| 정적 삼각형 | 206 | 22,558 | 118,133 | v2 목표 80,000~120,000 |
| 정적 그리기 호출 | 15 | 6 | 22 | 40 |
| 움직이는 삼각형 | 776 | 9,418 | 12,566 | 15,000 |
| 움직이는 그리기 호출 | 9 | 10 | 12 | 12 |
| 전체 삼각형 / 호출 | 982 / 24 | 31,976 / 16 | 130,699 / 34 | — |
| 텍스처, 밉 포함 | 5.35MiB | 22.02MiB | 23.42MiB | 24MiB |
| Archery3D 파일 합계 | 없음 | 3.17MiB | 8.78MiB | 20MiB |

v2 텍스처는 24,554,308바이트, 세 파일 합계는 9,207,717바이트다. 파일 모델의 움직이는 요소는 10,570삼각형·10호출이며 앱의 점수 면·거리 글자를 합치면 위 표가 된다. 정적 형상은 v1의 약 5.2배이며 당초 15만 상한의 약 79%를 쓴다.

[17 최종 계측](archery-blender-v2/metrics-17.json), [17e 최종 계측](archery-blender-v2/metrics-17e.json), [변경 전 계측](archery-blender/baseline-metrics.json)을 보관했다.

| 최종 계측 | iPhone 17 | iPhone 17e |
| --- | ---: | ---: |
| 화살 비동기 읽기 | 203.31ms | 203.31ms |
| 과녁 비동기 읽기 | 230.28ms | 230.25ms |
| 들판 비동기 읽기 | 353.50ms | 340.34ms |
| 비행 갱신 표본 | 162프레임 | 163프레임 |
| 평균 갱신 간격 | 16.66ms | 16.66ms |
| 중앙값 | 16.67ms | 16.67ms |
| 95백분위 | 16.68ms | 16.68ms |

읽기 시간은 메뉴의 비동기 읽기 경과 시간이며 메인 스레드 정지 시간이 아니다. 갱신 간격은 SceneEvents.Update 측정값으로 실기기 GPU 실행 시간은 아니다.

## 움직임 검토

`simctl recordVideo` 영상에서 장면별 여섯 프레임을 추출했다. 초 표시는 영상 시작 기준이다. 세 라운드 조준·비행·탄착, 짧은 발의 지면 접촉, 빗나간 발의 방어벽 접촉, 과녁 이동·바람 변화, 동작 줄이기를 확인했다. 확인한 비행에서 높은 사로 물체를 뚫는 모습은 보이지 않았으며 지면 탄착은 다져진 흙 위에 자연스럽게 남고 길 가장자리에는 짧은 풀이 보인다. 깃발과 바람자루의 수평 방향은 바람 캡슐과 맞고 무풍에는 늘어진다. 60m에서도 과녁 오른쪽 천의 강조색과 좌우 방향을 확인했다. 현재 게임의 생성 바람은 4m/s 미만이므로 강풍 자세는 실제 자산·장면 단위 시험으로 검증했다.

### iPhone 17

![17 1라운드](archery-blender-v2/round-1-17.jpg)

![17 2라운드](archery-blender-v2/round-2-17.jpg)

![17 3라운드](archery-blender-v2/round-3-17.jpg)

![17 짧은 발의 지면 탄착](archery-blender-v2/ground-17.jpg)

![17 과녁 밖 탄착](archery-blender-v2/outside-17.jpg)

![17 라운드 전환](archery-blender-v2/round-change-17.jpg)

![17 동작 줄이기](archery-blender-v2/reduced-17.jpg)

### iPhone 17e

![17e 1라운드](archery-blender-v2/round-1-17e.jpg)

![17e 2라운드](archery-blender-v2/round-2-17e.jpg)

![17e 3라운드](archery-blender-v2/round-3-17e.jpg)

![17e 짧은 발의 지면 탄착](archery-blender-v2/ground-17e.jpg)

![17e 과녁 밖 탄착](archery-blender-v2/outside-17e.jpg)

![17e 라운드 전환](archery-blender-v2/round-change-17e.jpg)

![17e 동작 줄이기](archery-blender-v2/reduced-17e.jpg)

원본 영상은 `build/blender/video/v2-soil-review-17.mp4`, `v2-soil-review-17e.mp4`이며 이번 화면 시험 5개의 흐름을 담았다.

깃발 확대 띠는 같은 실제 녹화의 2라운드 조준 구간을 잘라 천의 자세 변화를 보여 준다.

![17 깃발 움직임](archery-blender-v2/flag-17.jpg)

![17e 깃발 움직임](archery-blender-v2/flag-17e.jpg)

## 재생성 방법

```bash
# 세 모델을 만들거나 range를 target·arrow·axis로 바꿔 하나만 만든다.
caffeinate -dimsu bash Tools/Blender/build.sh archery
caffeinate -dimsu bash Tools/Blender/build.sh archery-range

# 파일 계약을 검사한다.
caffeinate -dimsu /Applications/Blender.app/Contents/MacOS/Blender \
  -b --factory-startup --python-exit-code 1 --python Tools/Blender/test_archery.py

# 지정한 두 기기에서 선택한 시험만 실행한다.
bash Tools/Blender/archery-test.sh \
  -only-testing:YachtDiceTests/ArcheryBlenderTests \
  -only-testing:YachtDiceUITests/ArcheryUITests

# 이번 캡처와 영상으로 비교 그림·프레임 띠를 다시 만든다.
caffeinate -dimsu python3 Tools/Blender/archery-report.py v2 v2-soil-review
```

Swift 수치가 바뀌면 `ARCHERY_EXPORT_JSON=1`로 JSON 일치 시험을 실행한다. 자세한 축·영상·뱀주사위 재생성 명령은 [v1 보고](2026-11-13-archery-blender-v1.md)에 남겼다. 미리보기는 `build/blender/previews/archery-*.png`, `.blend`와 중간 파일은 `build/blender/`에만 둔다. 고정 씨앗 713·7132·330을 사용하며 외부 모델·텍스처·HDRI·애드온을 쓰지 않았다.

## 정한 것과 남은 한계

정한 것: 화면을 흐르는 2D 바람 줄은 낮은 대비의 효과로 남겼다. 물체인 깃대·천만 3D로 옮겼으며, `archery.wind.flag` 접근성 요소는 바람 캡슐 `archery.wind`로 합쳤다. VoiceOver가 “오른쪽 뒤쪽, 초속 5.0미터”처럼 방향·세기를 읽고 무풍도 구분한다.

큰 바닥과 작은 조형은 1024px 아틀라스를 나눠 쓴다. 과녁은 1024px, 화살·그림자는 256px다. 풀은 세 가지 색 변화와 어두운 밑동·노을빛 끝을 담은 64px 공유 텍스처를 쓴다. 흙길은 배경 아틀라스에서 분리한 512px 텍스처를 4m마다 반복해 가까운 얼룩과 입자를 보존한다. 돌은 조금씩 밝고 어두운 회갈색 재질 세 개를 공유한다. 깃발 천의 주름 음영과 씨실 결은 64px 공유 텍스처에 구웠다. 실제 지형을 울퉁불퉁하게 만들지 않고 구운 결과 낮은 덮개로 깊이를 준다. 달무리는 64px 투명 텍스처다.

풀·돌과 산은 낮은 면 수의 조형이며 가까이에서 사실적인 잎맥까지 표현하지는 않는다. 옆 사로는 배경 조형으로 충돌·점수 대상이 아니다. 방어벽보다 크게 벗어나는 극단적인 빗나감은 기존 규칙대로 과녁 평면에 남는다. 실기기의 GPU·열·배터리 계측은 하지 않았다. 전체 시험은 main에 합친 뒤 진행한다.

## 커밋

- `a03f875` 짚 결속 줄·판자 방어벽과 접촉 깊이를 개선했다.
- `fe21b31` 풀밭·노을·이웃 사로·정자·거리 표시와 예산 시험을 반영했다.
- `94b6bf0` v1 보존본과 v2 비교·움직임·계측을 기록했다.
- `6f83671` 사로 중앙을 비우고 풀·자갈을 작게 다듬었다.
- 이번 마감 커밋은 발자국 제거·둥근 자갈 무리·풀 띠·3D 깃발과 새 시험을 담고 v2 그림·움직임·계측을 교체한다.

v1까지의 커밋 목록은 보존한 v1 보고에 있다.
