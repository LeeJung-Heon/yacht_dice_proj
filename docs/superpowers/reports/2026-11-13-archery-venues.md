# 활쏘기 사로 다양화

기존 해 질 녘 사로에 한낮 숲속·눈 덮인 아침·바닷가 절벽을 추가했다. 경기의 바람·물리·점수·거리·카메라·봇·미션은 바꾸지 않았다. 공용 과녁·화살 파일도 유지했다.

## 화면

왼쪽부터 해 질 녘, 숲, 눈, 해안이다.

![iPhone 17 20m](archery-venues/comparison-17-1.jpg)
![iPhone 17 60m](archery-venues/comparison-17-3.jpg)
![iPhone 17e 20m](archery-venues/comparison-17e-1.jpg)
![iPhone 17e 60m](archery-venues/comparison-17e-3.jpg)

각 사로의 Blender 20m·60m 미리보기와 두 기기의 메뉴·조준·비행·과녁 탄착·지면 탄착 그림을 `archery-venues/`에 보관한다. 보고서 그림은 원본 XCTest 캡처의 비율을 유지한 JPEG다.

## 선택과 읽기

사로 순서를 `dusk, forest, snow, coast`로 고정하고 `UInt32` 씨앗을 4로 나눈 나머지로 선택한다. `hashValue`·기기 시간·지역 설정을 쓰지 않는다. 온라인과 관전은 로컬 메뉴 선택을 무시하고 같은 열기 씨앗을 사용한다. 서버·DB를 변경하지 않았다.

메뉴는 무작위를 기본으로 하며 `archery.venue`에 선택을 기억한다. 명시한 로컬·봇 선택은 경기 기록의 선택적 `archeryVenue`에 남긴다. 무작위 기록은 문자열 `random`을 저장하고 이어할 때 열기 씨앗에서 다시 정한다. 이 필드가 없는 이전 버전의 활쏘기 기록은 원래의 해 질 녘으로 복원한다.

메뉴에서는 공용 화살·과녁과 선택 사로 하나만 준비한다. 무작위 메뉴의 미리보기 사로는 메뉴를 열 때 한 번 뽑는다. 경기 화면은 실제 씨앗이 정해진 뒤 필요한 자산을 비동기로 읽고 장면을 만든다. 원본 캐시는 공용 두 개와 사로 하나만 유지하며, 이미 표시한 장면은 복제본을 소유한다. `Entity.load` 동기 대비책을 제거했다. 구운 하늘 텍스처가 없을 때만 코드 하늘 재질을 적용한다.

## 예산과 성능

폴더 합계는 **25,037,372바이트(23.88MiB)**로 32MiB 이하다. 정적 수치는 바람자루를 제외한 메시를 세며 해안 깃발 줄까지 보수적으로 포함한다. 텍스처는 밉과 공용 과녁 면을 포함한다.

| 사로 | 정적 삼각형 | 호출 | 텍스처 MiB | USDZ MiB | 썸네일 / 세로 JPEG KiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| 해 질 녘 | 96,533 | 22 | 23.56 | 6.37 | 11.7 / 28.4 |
| 숲 | 87,361 | 13 | 23.54 | 6.30 | 12.4 / 29.5 |
| 눈 | 35,017 | 7 | 23.52 | 3.46 | 10.5 / 26.9 |
| 해안 | 107,493 | 15 | 23.54 | 6.65 | 8.8 / 29.5 |
| 한도 | 150,000 | 40 | 24 | 7 | 120 / 300 |

네 파일 모두 Y-up·미터 단위·사로 비움·평평한 바닥·바람자루 여섯 개·하늘 텍스처·JPEG 용량 검사를 통과했다. USD 검사도 네 파일 모두 통과했다. [검사 결과](archery-venues/asset-contract.txt)를 보관했다.

프레임 간격은 시뮬레이터 `SceneEvents.Update` 표본이며 실기기 GPU 시간은 아니다.

| 기기 / 사로 | 읽기 ms | 조준 평균 / P95 ms | 비행 평균 / P95 ms | 조준 / 비행 표본 |
| --- | ---: | ---: | ---: | ---: |
| 17 / dusk | 352.6 | 16.71 / 16.80 | 16.72 / 16.69 | 2566 / 1049 |
| 17 / forest | 286.2 | 16.72 / 16.79 | 16.66 / 16.69 | 2561 / 1053 |
| 17 / snow | 199.8 | 16.73 / 16.90 | 16.66 / 16.69 | 2571 / 1054 |
| 17 / coast | 325.1 | 16.93 / 17.00 | 16.67 / 16.69 | 2606 / 1053 |
| 17e / dusk | 349.4 | 16.73 / 16.79 | 16.67 / 16.69 | 2546 / 1053 |
| 17e / forest | 263.1 | 16.71 / 16.80 | 16.66 / 16.69 | 2621 / 1053 |
| 17e / snow | 201.8 | 16.70 / 16.95 | 16.66 / 16.69 | 2637 / 1053 |
| 17e / coast | 325.9 | 16.82 / 16.82 | 16.66 / 16.69 | 2596 / 1053 |

읽기는 메뉴 또는 경기 진입 시의 비동기 경과 시간이며 메인 스레드 정지 시간이 아니다. 비행 평균은 네 사로에서 60Hz에 가깝다. 표본은 최종 UI 실행에서 수집했으며 [원본 계측 JSON](archery-venues/metrics/)을 보관한다.

## 검증

- Xcode 27.1, iOS 26.5의 지정된 Archery iPhone 17·17e와 전용 `codex-archery-venues` derivedData만 사용했다.
- 활쏘기 규칙·비행 패키지 시험 19개와 봇 시험 4개가 통과했다.
- 기존 Blender 자산 시험 4개가 통과했다.
- 새 씨앗 선택 시험은 구현 전 실패를 확인했고, 고정 예시와 4,096개 씨앗 분포를 검사한다.
- 기존 활쏘기 단위 36개를 두 기기에서 실행했다. 초기 하늘 재사용 실패를 수정한 뒤 장면 시험 9개와 새 사로 시험 5개를 다시 실행해 두 기기 모두 통과했다. [최종 장면·사로 시험 결과](archery-venues/unit-tests.json)를 보관했다.
- 전체 활쏘기 UI 19개가 두 기기에서 모두 통과했다(38회 실행). 사로별 메뉴 선택·1R/3R 조준·비행·과녁/지면 탄착, 무작위, 눈 사로 이어하기, 온라인 가짜 방, 큰 글자, 봇 완주를 포함한다. [UI 결과](archery-venues/ui-tests.json)를 보관했다.

숲 수관의 일부가 사로 경계를 침범한 정점 검사 실패는 나무 중심을 바깥으로 옮겨 해결했다. 첫 해 질 녘 모델이 파일당 7MiB를 넘어 풀 무리의 잎 수를 6개에서 4개로 줄였다. 초기 UI 시험에서 화면 바깥 썸네일을 잘못 누른 것을 캡처로 찾아 스크롤과 실제 장면 이름 검사를 추가했다. 하늘 재사용 시험은 코드 생성 텍스처 대신 USD 하위 메시의 구운 텍스처를 검사하도록 고쳤다. 시뮬레이터 실행기 Busy 오류 때 지정한 두 기기만 다시 시작했다.

## 재생성

```bash
caffeinate -dimsu bash Tools/Blender/build.sh archery-range-dusk
caffeinate -dimsu bash Tools/Blender/build.sh archery-range-forest
caffeinate -dimsu bash Tools/Blender/build.sh archery-range-snow
caffeinate -dimsu bash Tools/Blender/build.sh archery-range-coast
caffeinate -dimsu /Applications/Blender.app/Contents/MacOS/Blender \
  -b --factory-startup --python-exit-code 1 --python Tools/Blender/test_venues.py
caffeinate -dimsu bash Tools/Blender/archery-test.sh \
  -only-testing:YachtDiceUITests/ArcheryUITests
caffeinate -dimsu python3 Tools/Blender/archery-venues-report.py
```

`archery-venues-report.py`에 최종 `.xcresult` 경로를 인자로 주면 해당 실행의 그림과 시험 요약을 정리한다.

모든 모델·텍스처를 Blender 5.3.0 스크립트로 만들었다. 외부 자산·HDRI·애드온·브라우저는 사용하지 않았다. 오래 걸리는 생성·시험은 caffeinate로 감쌌다.

## 남은 연동

공용 `SceneLoadingCover`가 main에 들어왔다는 알림은 아직 받지 않았다. 지시대로 별도 로딩 덮개를 만들지 않았다. 세로 JPEG 네 장은 후속 연동에 사용할 수 있다. push·merge는 하지 않았다.

## 커밋

- `475224b` 공통 사로 틀·씨앗 규칙·비동기 읽기를 만든다.
- `a187e20` 한낮 숲속 사로를 추가한다.
- `49061cd` 눈 덮인 아침 사로를 추가한다.
- `65dbd34` 해안 사로·바람 깃발 줄·하늘 대비책을 추가한다.
- `20803f0` 숲 수관을 사로 경계 밖으로 옮긴다.
- `0dd95a1` 메뉴 선택·이어하기·기록 호환과 검증을 연결한다.
- 마감 커밋은 이 보고서와 비교 그림·시험 결과·계측을 담는다.

## v2 해 질 녘 복원

하늘을 Standard 보기 변환으로 굽고 높이 기준 UV를 복원했다. 원래 다섯 색의 노을·별 140개·달무리를 유지했다. 1R·3R을 원본 v2 캡처와 비교했다. 두 기기의 해 질 녘 UI 시험이 통과했다. 정자를 가까이 담는 메뉴 그림으로 바꿨다.

![해 질 녘 1R v1/v2](archery-venues/dusk-v1-v2-1.jpg)
![해 질 녘 3R v1/v2](archery-venues/dusk-v1-v2-3.jpg)
