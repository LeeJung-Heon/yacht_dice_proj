# 활쏘기 사로 v2와 로딩 덮개

네 사로의 하늘·원경·중경·방어벽과 대표 그림을 다듬었다. 이후 main `4e183f1`을 `63381f9`로 합쳐 공용 `SceneLoadingCover`를 연결했다. 겨루기의 좌표·거리·바람·물리·점수·카메라는 유지했다. push는 하지 않았다.

[v1 보고서와 당시 계측](2026-11-13-archery-venues-v1.md)을 따로 보존했다. 아래 사로별 비교는 왼쪽부터 원본 해 질 녘 v2, 이번 작업 v1, 다듬은 v2다.

## 사로별 변경과 비교

### 해 질 녘

하늘은 Standard 보기 변환과 높이 기준 UV를 사용한다. 원래 남색→남보라→장밋빛→호박빛의 다섯 색 `142139·27334E·6C576E·B37D79·CFAD85`, 별 140개와 달무리를 복원했다. 실제 USDZ 안의 PNG 색을 검사해 감마·보기 변환 회귀를 잡는다. 대표 그림은 정자와 노을을 담는다.

![해 질 녘 1R](archery-venues/dusk-v1-v2-1.jpg)
![해 질 녘 3R](archery-venues/dusk-v1-v2-3.jpg)

### 한낮 숲속

높은 해·뭉게구름·완만한 숲 구릉을 여러 겹 배치했다. 활엽수는 가지와 공유 잎 텍스처를 가진 수관으로, 침엽수는 처진 가지 7단으로 바꿨다. 풀·낙엽·고사리·이끼 바위로 중경을 채우고 길에는 그림자 띠와 빛 얼룩을 구웠다. 왼쪽 통나무 사대·벤치와 오른쪽 반짝이는 개울을 1R에서 확인했다. 통나무·짚단 방어벽은 과녁 받침을 따라 이동한다.

![숲 1R](archery-venues/forest-v1-v2-1.jpg)
![숲 3R](archery-venues/forest-v1-v2-3.jpg)

### 눈 덮인 아침

낮은 해와 분홍빛 층구름, 뾰족한 설산 세 겹을 만들었다. 소나무는 어두운 가지 사이에 눈이 얹힌 7단 형태다. 눈 둔덕·마른 풀·발자국·썰매 자국·가까운 눈 알갱이와 긴 그림자를 넣었다. 푸른 얼음·균열·눈 가장자리의 호수, 장작 벽·밝은 창·굴뚝 연기의 오두막, 울타리 기둥과 판자벽의 눈 모자를 1R·3R에서 확인했다.

연기의 투명도 지도가 Unlit 변환에서 사라지는 문제를 실패 시험으로 확인하고 수정했다. 작은 조준 화면에서는 가는 연속 곡면이 연기의 중심을 드러낸다. 텍스처 계측에도 투명도 지도를 포함했다.

![눈 1R](archery-venues/snow-v1-v2-1.jpg)
![눈 3R](archery-venues/snow-v1-v2-3.jpg)

### 바닷가 절벽

산맥을 낮은 곶·섬과 수평선으로 바꿨다. 물결·햇빛 반짝임·흰 파도 마루와 바위 해안을 넣었다. 낮은 조준 시점에서도 거품이 보이도록 물가의 앞쪽 바위를 낮췄다. 모래빛 지면·바위 무리·바람에 휜 갈대·깃발 줄로 중경을 채웠다. 흰 탑·붉은 띠·어두운 등실의 등대와 풍화된 회색 판자·밧줄 방어벽을 구별했다.

오른쪽 바위를 키웠을 때 사로 안으로 들어온 정점을 검사로 잡았다. 해당 바위만 작게 유지해 |x|≤6 경기 구역을 비웠다. 대표 그림은 등대와 바다를 담는다. 생성 스크립트는 굽기가 끝난 장면을 앱과 같은 Unlit 색으로 렌더한다.

![해안 1R](archery-venues/coast-v1-v2-1.jpg)
![해안 3R](archery-venues/coast-v1-v2-3.jpg)

## 두 기기의 최종 조준 화면

![iPhone 17 1R](archery-venues/comparison-17-1.jpg)
![iPhone 17 3R](archery-venues/comparison-17-3.jpg)
![iPhone 17e 1R](archery-venues/comparison-17e-1.jpg)
![iPhone 17e 3R](archery-venues/comparison-17e-3.jpg)

사로 넷 × 기기 둘의 메뉴·1R·3R·비행·과녁 탄착·지면 탄착 그림과 Blender 두 각도를 [그림 폴더](archery-venues/)에 보관했다.

## 예산과 계측

정적 삼각형은 바람자루를 제외한 USD 메시 기준이다. 텍스처는 공용 과녁·화살과 생성 과녁 면을 포함하고, PNG 원래 해상도에 RGBA와 전체 밉을 적용한 보수적인 상한이다. 실제 장면 계측은 공유 자원을 중복해서 세지 않는다.

| 사로 | 정적 삼각형 | 정적 호출 | USDZ MiB | 텍스처 상한 MiB | 세로/썸네일 KB |
|---|---:|---:|---:|---:|---:|
| 해 질 녘 | 96,533 | 22 | 6.34 | 23.73 | 30.3 / 10.5 |
| 한낮 숲속 | 105,524 | 21 | 7.58 | 23.79 | 53.5 / 18.7 |
| 눈 덮인 아침 | 105,845 | 19 | 7.15 | 23.88 | 45.0 / 19.5 |
| 바닷가 절벽 | 95,605 | 26 | 6.94 | 20.06 | 37.4 / 13.0 |

`Archery3D` 합계는 29.18MiB다. 사로당 9만~15만 삼각형·40호출·8MiB, 텍스처 24MiB, 폴더 34MiB, 세로 그림 300KB·썸네일 120KB 한도를 통과했다.

프레임 간격은 RealityKit 장면 갱신 이벤트의 간격이며 GPU 실행 시간은 아니다. 아래는 최종 UI 실행의 평균 / 95백분위(ms)다. 파일 읽기는 메뉴 미리 읽기를 포함한 최초 자산 읽기 계측이며 화면 전체 대기 시간과 다르다.

| 기기·사로 | 사로 읽기 ms | 조준 평균 / p95 | 비행 평균 / p95 | 장면 호출 |
|---|---:|---:|---:|---:|
| 17 · 해 질 녘 | 313.1 | 16.78 / 16.95 | 16.67 / 16.69 | 34 |
| 17 · 한낮 숲속 | 345.4 | 16.76 / 16.95 | 16.65 / 16.69 | 33 |
| 17 · 눈 덮인 아침 | 321.9 | 16.81 / 17.20 | 16.67 / 16.69 | 31 |
| 17 · 바닷가 절벽 | 300.2 | 16.76 / 16.83 | 16.65 / 16.70 | 38 |
| 17e · 해 질 녘 | 324.6 | 16.76 / 17.04 | 16.67 / 16.69 | 34 |
| 17e · 한낮 숲속 | 343.9 | 16.79 / 16.94 | 16.65 / 16.69 | 33 |
| 17e · 눈 덮인 아침 | 337.8 | 16.84 / 17.20 | 16.67 / 16.69 | 31 |
| 17e · 바닷가 절벽 | 280.7 | 16.78 / 17.08 | 16.69 / 16.70 | 38 |

[자산 예산·해시](archery-venues/asset-budgets.json)와 [원본 계측 JSON](archery-venues/metrics/)을 보관했다. 다른 사로의 조준·비행 간격은 해 질 녘과 같은 약 16.7ms 수준이다.

## 사로 선택과 읽기

- 로컬·컴퓨터 대전은 메뉴에서 고른 사로를 `archery.venue`에 기억하고 경기 기록에 저장한다. 예전 활쏘기 기록은 해 질 녘으로 읽는다.
- 무작위·온라인·관전은 `seed % 4`를 고정된 `[dusk, forest, snow, coast]` 순서에 적용한다. Swift `hashValue`나 기기별 난수는 사용하지 않는다. 같은 씨앗의 양쪽 세션과 관전자, 4,096개 씨앗 분포를 검사했다.
- 공용 화살·과녁과 필요한 사로 하나만 비동기로 읽는다. 이전 사로 원본은 놓으며 동기 `copy` 대비책은 없다.
- 열기 전 로그에도 임시 씨앗이 있는 점을 고려해 `needsOpening`이 끝나야 실제 사로를 읽는다. 열기 완료 여부도 읽기 작업의 식별자에 포함한다.

## 공용 로딩 덮개

사로별 v2 세로 그림과 사로 이름을 `SceneLoadingCover`에 전달한다. 과녁 세 개가 순서대로 밝아지는 표시기를 사용한다. 첫 장면 갱신 3회를 확인하고 200ms 이내 준비된 경우 덮개를 생략한다. 표시했다면 최소 600ms 유지한 뒤 250ms 동안 투명해진다. 동작 줄이기는 크기를 고정하고 120ms 흐림을 쓴다. 투명한 프레임을 전달한 뒤 덮개를 제거하고 조준 입력을 연다.

밝은 숲·눈·해안 그림 위의 상태 막대는 어둡게, 해 질 녘은 밝게 표시한다. 덮개가 사라지면 경기 화면의 밝은 상태 막대로 돌아간다.

실패 화면에는 다시 시도·나가기가 있다. 재시도는 이전 완료 작업을 취소하고 다시 읽는다. 나가기는 기존 활쏘기 메뉴/토너먼트 복귀 흐름을 따른다. `archery.loading`과 하위 `.retry`·`.leave` 식별자, 접근성 모달과 준비 후 사로 초점 이동을 연결했다. 최대 글자 크기에서 실패 문구와 44pt 이상 버튼을 확인했다. VoiceOver 직접 낭독은 실시하지 않았다.

로딩 중 도착한 온라인 수는 지난 비행을 재생하지 않고 최신 점수·차례를 반영한다. 서버가 판을 끝내면 덮개를 거두고 결과를 보인다. 서버 시계는 멈추지 않는다. 지연·최초 실패·갱신 주입은 DEBUG 실행 인자에만 들어간다.

![17 로딩 네 사로](archery-venues/loading/comparison-17.jpg)
![17e 로딩 네 사로](archery-venues/loading/comparison-17e.jpg)
![큰 글자 재시도](archery-venues/loading/loading-failure-large-17.jpg)

[17 일반 전환 영상](archery-venues/loading/loading-normal-17.mp4)과 [17e 동작 줄이기 영상](archery-venues/loading/loading-reduced-17e.mp4)을 30fps로 나눠 확인했다. 덮개가 흐려지는 동안 뒤의 3D 사로가 그려져 있으며, 흐림 도중 빈 장면이 나타나지 않았다.

![17 전환 프레임](archery-venues/loading/loading-normal-17-transition.jpg)
![17e 동작 줄이기 프레임](archery-venues/loading/loading-reduced-17e-transition.jpg)

## 검증

- 관련 단위 시험 61개(활쏘기 47개·공용 자산 14개)를 두 기기에서 통과했다. 매개변수 반복을 포함하면 기기마다 98회다. 실패·건너뜀은 없다. [단위 결과](archery-venues/unit-tests.json)를 보관했다.
- 기존 활쏘기 UI 19개와 로딩 UI 5개, 합계 24개를 두 기기에서 통과했다(총 48회). 메뉴·무작위·이어하기·온라인 씨앗, 사로별 1R·3R·비행·탄착, 컴퓨터 완주와 로딩 실패·재시도·나가기·온라인 갱신·서버 종료를 포함한다. [UI 결과](archery-venues/ui-tests.json)를 보관했다.
- 상태 막대 대비 수정 뒤 네 사로 로딩·준비 전환을 두 기기에서 다시 통과하고 최종 캡처를 교체했다. [추가 UI 결과](archery-venues/loading/palette-tests.json)를 보관했다.
- GameCore 활쏘기 19개, GameBots 활쏘기 4개를 통과했다. Blender 기존 검사 4개와 사로 검사 2개(사로 넷 전체)를 통과했다. [최종 자산 검사](archery-venues/asset-contract.txt)를 보관했다.
- Release 시뮬레이터 빌드를 통과했다. 실행 파일에 새 DEBUG 인자 `-archeryLoadDelay`·`-archeryLoadFail`·`-archeryLoadIncoming`이 없는 것을 확인했다. [Release 검증 기록](archery-venues/release-build.json)을 보관했다.

Supabase의 초기 세션 알림 경고는 v1 실행과 최종 UI 실행에 동일하게 남아 있다. 이번 사로 작업의 실패는 아니며 인증 설정은 변경하지 않았다. 앱 전체 시험은 지시대로 실행하지 않았다.

초기 실패는 노을 색 변환, 통나무 방어벽의 받침 부착, 연기의 투명도 지도 누락, 사로를 침범한 해안 바위, 열기 전 장면 읽기였다. 각각 원인을 고친 뒤 관련 검사와 화면을 다시 확인했다. 숲 UI의 터치 이벤트 시간 초과는 지정한 두 시뮬레이터 재시작 후 해소했다. 로딩 UI에서 드러난 경고창 간섭은 시험 우회 대신 열기 완료 조건을 바로잡아 해결했다.

## 재생성과 검토 환경

Xcode 27.1·iOS 26.5·Blender 5.3.0을 사용했다. 지정된 Archery iPhone 17·17e와 `codex-archery-venues` derivedData만 사용했다. 다른 작업의 시뮬레이터·워크트리는 건드리지 않았다. 모든 자산은 스크립트로 만들었으며 외부 모델·텍스처·HDRI·애드온·브라우저는 사용하지 않았다. 오래 걸리는 작업은 caffeinate로 감쌌다.

```bash
caffeinate -dimsu bash Tools/Blender/build.sh archery-range-dusk
caffeinate -dimsu bash Tools/Blender/build.sh archery-range-forest
caffeinate -dimsu bash Tools/Blender/build.sh archery-range-snow
caffeinate -dimsu bash Tools/Blender/build.sh archery-range-coast
caffeinate -dimsu /Applications/Blender.app/Contents/MacOS/Blender \
  -b --factory-startup --python-exit-code 1 --python Tools/Blender/test_venues.py
caffeinate -dimsu bash Tools/Blender/archery-test.sh -configuration Debug \
  -only-testing:YachtDiceUITests/ArcheryUITests \
  -only-testing:YachtDiceUITests/ArcheryLoadingUITests
python3 Tools/Blender/archery-venues-report.py <최종.xcresult>
```

## 커밋

- `475224b` 공용 틀·씨앗 규칙·비동기 읽기를 만든다.
- `a187e20` 숲 사로를 추가한다.
- `49061cd` 눈 사로를 추가한다.
- `65dbd34` 해안 사로를 추가한다.
- `20803f0` 숲 수관을 사로 밖으로 옮긴다.
- `0dd95a1` 메뉴·이어하기·기록 호환과 검증을 연결한다.
- `a968cf0` v1 보고와 증거를 정리한다.
- `363c40c` 해 질 녘 노을과 정자를 복원한다.
- `61477e3` 숲의 수관·물길·그림자를 채운다.
- `700ce3d` 설산·호수·오두막 연기를 다듬는다.
- `2434c73` 해안의 파도·바위·등대를 채운다.
- `63381f9` main의 공용 로딩 덮개를 합친다.
- `301a19c` 첫 프레임까지 공용 로딩 덮개를 보인다.
- `35a94a8` 밝은 로딩 하늘의 상태 막대 대비를 높인다.
- 마감 커밋에 최종 보고서·캡처·영상·계측을 담는다.
