# 활쏘기 Blender 최종 보고

`feat/archery-blender`에서 활쏘기 들판을 Blender 모델로 바꿨다. 화살·과녁·들판의 세 USDZ를 메뉴에서 비동기로 읽고 복제한다. 점수 면, 2D 활, 머리글과 게이지, 물리·점수·투영·카메라 동작을 보존했다. push와 merge는 하지 않았다.

정자·소나무·바위·풀·산·별·달·등불을 사로 밖에 배치했다. 빛과 그림자를 색 아틀라스에 구워 UnlitMaterial로 표시한다. 과녁은 투명 접지 그림자와 함께 20·40·60m로 이동한다. 양쪽 여섯 바람자루는 원본의 쉬는 변환에 풍향·풍속 자세와 작은 펄럭임을 더한다. 무풍에는 아래로 늘어지고 4m/s부터 수평이 되며 동작 줄이기에서는 펄럭이지 않는다.

**전체 시험은 main에 합친 뒤 진행한다.** 11월 13일 전달받은 시험 범위 조정에 따라 이 가지에서는 아래 관련 시험만 실행했다.

## 검증 결과

기기는 지정된 iPhone 17 `67F240F0`와 iPhone 17e `6617A6F9`이며 Xcode 27.1·iOS 26.5를 사용했다. 전용 derivedData와 caffeinate를 사용했고 다른 작업의 시뮬레이터·워크트리는 조작하지 않았다.

| 검증 | 기기별 결과 |
| --- | --- |
| 변경 전 ArcheryUITests | 12개 통과 |
| ArcheryScene·Drawing·AimSession·OnlineMatchArchery·새 Blender 시험 | 46개 통과 |
| ArcheryUITests와 추가 빗나감·동작 줄이기 시험 | 13개 통과 |
| SnakesBlenderTests·SnakesBlenderAssetTests | 22개 통과 |
| 최종 묶음 | 74개 통과, 실패 0개 |

최종 묶음 74개는 활쏘기 단위 46개, 뱀주사위 회귀 22개, 변경 전 예산 계측 1개, 최종 UI 캡처 5개다. 마지막 UI 묶음에는 새 짧은 발의 실제 비행 시험이 포함된다. 따라서 고유 UI 시험 14개를 검증했다. 전체 13개 UI가 통과한 뒤 방어벽 접촉 위치를 수정했고 관련 화면 5개를 다시 검증했다. 시간 초과 재시도나 소리 설정 변경은 필요하지 않았다.

JSON은 Swift 시험으로 내보내고 바이트 일치를 검사했다. 네 축 표지는 RealityKit에서 1mm 이내로 일치했다. 실제 읽은 정점으로 사로의 지면 높이·장애물, 과녁 면 앞 공간, 촉 원점·방향을 검사했다. 실제 USD 메시의 방어벽 교차 검사로 빗나간 촉과 벽의 33cm 간격을 재현했고 벽 앞면을 +0.015m로 옮겨 해결했다.

`test_archery.py`, 세 파일과 축 표지의 `usdchecker`, 뱀주사위 `test_assets.py`를 통과했다. 여섯 뱀주사위 파일을 이 워크트리에서 다시 생성해 **노드별 USD 속성·연결·관계와 모든 PNG 바이트의 일치**를 확인했다. USD 노드 저장 순서로 패키지 바이트는 달랐으므로 원래 여섯 파일을 복원했다. 공용 `common.py`·`bake.py`는 변경하지 않았고 `build.sh`에 활쏘기 분기만 추가했다. [재생성 비교 기록](archery-blender/snakes-rebuild-comparison.json)에 차이를 구분해 남겼다.

검사 도구의 USD 비교에서 임시 Stage 수명 때문에 Blender가 한 차례 종료됐다. Stage 참조를 유지하도록 비교 도구를 수정한 뒤 통과했다. 앱이나 모델의 실패는 아니었다.

결과 묶음은 `build/blender/final-archery-unit.xcresult`, `final-archery-ui.xcresult`, `final-review.xcresult`다. 임시 변경 전 계측 클래스는 앱과 시험 소스에서 제거했고 `build/blender/ArcheryBaselineMeasurement.swift`에 보관했다.

## 예산과 계측

기준은 `0cbc5ac`의 실제 절차적 장면이며 최종 수치는 RealityKit이 읽은 메시·텍스처로 확인했다. 점수 면도 포함했다.

| 항목 | 변경 전 | 변경 후 | 한도 |
| --- | ---: | ---: | ---: |
| 정적 삼각형 | 206 | 22,558 | 150,000 |
| 정적 그리기 호출 | 15 | 6 | 40 |
| 움직이는 삼각형 | 776 | 9,418 | 15,000 |
| 움직이는 그리기 호출 | 9 | 10 | 12 |
| 전체 삼각형 / 호출 | 982 / 24 | 31,976 / 16 | — |
| 텍스처, 밉 포함 | 5.35MiB | 22.02MiB | 24MiB |
| Archery3D 파일 합계 | 없음 | 3,319,522바이트, 3.17MiB | 20MiB |

파일 모델만 세면 움직이는 요소는 9,322삼각형·9호출이다. 위 표는 앱의 과녁 면 96삼각형·1호출을 더한 값이다. [변경 전 계측](archery-blender/baseline-metrics.json), [17 계측](archery-blender/metrics-17.json), [17e 계측](archery-blender/metrics-17e.json)을 함께 보관했다.

| 최종 계측 | iPhone 17 | iPhone 17e |
| --- | ---: | ---: |
| 화살 비동기 읽기 | 180.07ms | 163.21ms |
| 과녁 비동기 읽기 | 171.74ms | 159.94ms |
| 들판 비동기 읽기 | 157.04ms | 157.22ms |
| 비행 중 갱신 표본 | 161프레임 | 163프레임 |
| 평균 갱신 간격 | 16.76ms | 16.61ms |
| 중앙값 | 16.67ms | 16.67ms |
| 95백분위 | 16.72ms | 16.70ms |

읽기 시간은 메뉴의 비동기 읽기 경과 시간이며 메인 스레드를 그 시간 동안 막았다는 뜻이 아니다. 갱신 간격은 SceneEvents.Update 측정값으로 GPU 실행 시간이나 실기기 측정값은 아니다. 앞선 1,054프레임 측정에서도 두 기기 모두 평균 16.65~16.66ms, 95백분위 16.69ms였다.

## 전후 화면

각 그림의 위가 변경 전, 아래가 최종이다. 열은 1R 조준·2R 조준·3R 조준·비행·과녁 탄착·지면 탄착 순서다. 동일한 게임 흐름을 실제로 실행했으므로 바람·점수는 실행마다 다를 수 있다.

![iPhone 17 전후 여섯 화면](archery-blender/comparison-17.jpg)

![iPhone 17e 전후 여섯 화면](archery-blender/comparison-17e.jpg)

원본 PNG는 `build/blender/captures/before/`, `interim/`, `final/`에 있다. 각 폴더의 `archeryiphone17-` 또는 `archeryiphone17e-` 뒤에 `aim-1r`, `aim-2r`, `aim-3r`, `fix-flight`, `fix-impact-3r`, `fix-miss`를 붙이면 여섯 화면이다. 작업 범위를 이 워크트리로 제한하라는 지시에 따라 메인 체크아웃으로 복사하지 않았다.

## 움직임 검토

실제 `simctl recordVideo` 녹화에서 장면마다 여섯 프레임을 추출했다. 아래 초 표시는 영상 시작 기준이다. 두 기기에서 세 라운드의 비행·탄착, 짧은 발의 지면 접촉, 과녁 밖 방어벽 접촉, 과녁 이동과 바람 변화, 동작 줄이기를 확인했다. 확인한 비행에서 사로 물체 관통은 보이지 않았다. 2D 바람 표시와 바람자루의 수평 방향이 같았으며 무풍과 약한 바람에서는 아래로 늘어졌다.

### iPhone 17

1라운드 조준·비행·탄착이다.

![17 1라운드](archery-blender/round-1-17.jpg)

2라운드다.

![17 2라운드](archery-blender/round-2-17.jpg)

3라운드다.

![17 3라운드](archery-blender/round-3-17.jpg)

짧은 발의 비행과 지면 탄착이다.

![17 지면](archery-blender/ground-17.jpg)

빗나간 발의 방어벽 탄착이다.

![17 빗나감](archery-blender/outside-17.jpg)

라운드 전환과 과녁 이동·바람 변화다.

![17 라운드 전환](archery-blender/round-change-17.jpg)

동작 줄이기에서는 비행 없이 결과로 이동한다.

![17 동작 줄이기](archery-blender/reduced-17.jpg)

### iPhone 17e

![17e 1라운드](archery-blender/round-1-17e.jpg)

![17e 2라운드](archery-blender/round-2-17e.jpg)

![17e 3라운드](archery-blender/round-3-17e.jpg)

![17e 지면](archery-blender/ground-17e.jpg)

![17e 빗나감](archery-blender/outside-17e.jpg)

![17e 라운드 전환](archery-blender/round-change-17e.jpg)

![17e 동작 줄이기](archery-blender/reduced-17e.jpg)

원본 영상은 `build/blender/video/final-review-17.mp4`와 `final-review-17e.mp4`다. 앞선 전체 활쏘기 UI 녹화는 `archery-17.mp4`, `archery-17e.mp4`다.

## 재생성 방법

```bash
# 활쏘기 세 파일을 모두 만든다.
caffeinate -dimsu bash Tools/Blender/build.sh archery

# 선택한 요소만 만든다. target, range, axis도 같은 방식이다.
caffeinate -dimsu bash Tools/Blender/build.sh archery-arrow

# Swift 수치가 바뀌었으면 JSON을 다시 내보낸다.
ARCHERY_EXPORT_JSON=1 bash Tools/Blender/archery-test.sh \
  '-only-testing:YachtDiceTests/ArcheryBlenderTests/모델_JSON은_실제_카메라와_엔진_수치에_일치한다()'

# Blender 파일 계약을 검사한다.
caffeinate -dimsu /Applications/Blender.app/Contents/MacOS/Blender \
  -b --factory-startup --python-exit-code 1 --python Tools/Blender/test_archery.py

# 지정한 두 기기에서 관련 시험만 실행한다.
bash Tools/Blender/archery-test.sh \
  -only-testing:YachtDiceTests/ArcheryBlenderTests \
  -only-testing:YachtDiceUITests/ArcheryUITests

# 영상과 결과 묶음을 남긴다. 사용하지 않은 실행 이름을 준다.
caffeinate -dimsu bash Tools/Blender/archery-record.sh archery-review-next
```

미리보기는 `build/blender/previews/archery-*.png`이며 `.blend`와 굽기 중간 파일은 `build/blender/`에만 둔다. 고정 씨앗은 713이다. 외부 모델·텍스처·HDRI·애드온을 사용하지 않았다. `archery-report.py`는 이번 `final-review` 영상과 캡처로 비교 그림과 프레임 띠를 다시 만든다. 실행에 ffmpeg와 Pillow를 사용한다.

뱀주사위 재생성 비교는 먼저 기존 여섯 파일을 `build/blender/snakes-before/`에 복사하고 `build.sh all --no-render`, `archery-snakes-regression.py`, `test_assets.py` 순으로 실행한다. 비교 도구는 Blender의 USD 모듈을 사용하므로 위 Blender 실행 형식으로 실행한다.

## 정한 것과 남은 아쉬움

바닥과 작은 조형은 1024px 아틀라스를 나눠 쓴다. 과녁은 1024px, 화살과 그림자는 256px다. 하늘 돔의 형상은 모델에 두고 기존 하늘 그라디언트 캐시를 재사용해 기존 텍스처 공유 계약을 지켰다. 바람자루 기둥은 ±7.8m에 두어 어느 방향으로 돌아도 사로를 비운다. 대표 정자는 왼쪽 먼 언덕에 두어 과녁 면보다 밝거나 크게 보이지 않도록 했다.

원거리 별과 잔디 결은 폰 화면에서 작고 은은하다. 가까운 흙길은 단순한 표면으로 보이며, 개별 풀잎 수준의 표현은 하지 않았다. 방어벽보다 크게 벗어나는 극단적인 빗나감은 기존 규칙대로 과녁 평면에 남는다. 이번 검토는 지정된 시뮬레이터에서 수행했으며 실기기 GPU와 열·배터리 계측은 하지 않았다. 전체 시험은 main에 합친 뒤 진행한다.

## 커밋

- `b57fac1` 생성·축 검증 파이프라인을 마련했다.
- `686b710` 세 깃·오늬 화살을 만들었다.
- `8bb8653` 과녁·방어 그물·접지 그림자를 만들었다.
- `944f29b` 사로 연결과 중간 검증을 기록했다.
- `c581e17` 저녁 배경과 여섯 바람자루를 완성했다.
- `f913750` 빗나간 화살의 방어벽 접촉과 검증 도구를 마무리했다.
- 최종 보고 커밋은 이 문서와 비교 이미지·프레임·계측 기록을 담는다.
