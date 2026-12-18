# 숨쉬는 동네 — 우리 동네 실시간 대기질 대시보드

Flutter Web, Firebase, 공공데이터포털 Open API로 만든 실시간 대기질 조회 웹앱입니다.

- **과목** : 2026 기말 해커톤
- **소속** : 소프트웨어융합과 나다연
- **배포 링크** : https://a01026451953-afk.github.io/air-dashboard/
- **레포지토리** : https://github.com/a01026451953-afk/air-dashboard

<br>

| 로그인 | 대기질 대시보드 | 마이페이지 |
|:---:|:---:|:---:|
| ![로그인](screenshots/login.png) | ![대시보드](screenshots/dashboard.png) | ![마이페이지](screenshots/mypage.png) |

<br>

---

## 1. 프로젝트 주제

### 1-1. 선정한 공공데이터 API

| 항목 | 내용 |
|---|---|
| API 명칭 | 한국환경공단_에어코리아_대기오염정보 |
| 사용 오퍼레이션 | `getCtprvnRltmMesureDnsty` (시도별 실시간 측정정보 조회) |
| 요청 파라미터 | `serviceKey`, `returnType=json`, `sidoName`, `numOfRows`, `pageNo`, `ver=1.0` |
| 활용 데이터 | 측정소명, 측정 시각, 미세먼지(PM10), 초미세먼지(PM2.5), 오존(O₃), 이산화질소(NO₂) |

<br>

### 1-2. 서비스 기획 의도

**문제**

- 미세먼지 정보는 숫자로만 제공되는 경우가 많습니다.
- 그래서 "오늘 마스크를 써야 하는지"를 바로 판단하기 어렵습니다.
- 내가 사는 동네의 측정소를 매번 다시 찾아야 하는 번거로움도 있습니다.

**해결**

- 수치를 **4단계 등급 색상**(좋음 · 보통 · 나쁨 · 매우나쁨)으로 바꿨습니다.
- 등급마다 **행동 가이드 문구**를 함께 보여 줘서 한눈에 판단할 수 있습니다.

**개인화**

- 자주 보는 측정소를 **내 동네(즐겨찾기)** 로 저장할 수 있습니다.
- 측정소마다 **한 줄 메모**를 남길 수 있습니다.
- 로그인만 하면 나만의 대기질 대시보드를 바로 볼 수 있습니다.

**타깃 사용자**

- 출퇴근·통학 전에 공기 상태를 빠르게 확인하고 싶은 사람
- 호흡기가 민감한 사람
- 아이와 외출 계획을 세우는 보호자

<br>

---

## 2. 기능 및 구성

### 2-1. 필수 기본 기능 : 회원 관리 (Firebase Authentication)

| 기능 | 설명 |
|---|---|
| 회원가입 | 이메일 형식 ID, 비밀번호(6자 이상), 이름 입력 |
| 회원 정보 저장 | 가입 시 이름·이메일을 Firestore `users/{uid}` 문서에 저장 |
| 로그인 / 로그아웃 | 이메일·비밀번호 로그인, 마이페이지에서 로그아웃 |
| 로그인 상태 유지 | `authStateChanges()` 스트림으로 로그인 여부에 따라 화면 자동 전환 |
| 오류 안내 | 이메일 형식 오류, 비밀번호 불일치, 중복 가입 등을 한국어 메시지로 안내 |

<br>

### 2-2. 자율 선택 기능 (3종 구현)

**① 탐색 및 필터링**

- 17개 시·도 선택 칩으로 지역별 실시간 데이터 조회
- 측정소 이름 키워드 검색 (예: "종로구")
- 정렬 : 이름순 / 나쁜순(미세먼지 높은 순) / 좋은순
- "내 동네만" 필터로 즐겨찾기한 측정소만 보기

**② 개인화 저장 : 즐겨찾기 + 마이페이지 (Firestore 연동)**

- 측정소 카드의 ☆ 버튼으로 즐겨찾기 추가 / 삭제
- `snapshots()` 스트림을 사용해 변경 사항이 화면에 실시간 반영
- 마이페이지에서 저장한 측정소들의 현재 등급과 수치를 모아서 조회

**③ 사용자 기록 : 한 줄 메모**

- 저장한 측정소마다 메모 작성 및 수정 (최대 40자)
- 예시 : "출근길 체크!", "학교 근처"

<br>

### 2-3. 대기질 등급 기준 (환경부 기준 적용)

| 등급 | PM10 (㎍/㎥) | PM2.5 (㎍/㎥) | 색상 | 안내 문구 |
|---|---|---|---|---|
| 😊 좋음 | 0 ~ 30 | 0 ~ 15 | 파랑 | 산책하기 좋은 날 |
| 🙂 보통 | 31 ~ 80 | 16 ~ 35 | 초록 | 민감군만 조심 |
| 😷 나쁨 | 81 ~ 150 | 36 ~ 75 | 주황 | 마스크 챙기기 |
| 🚨 매우나쁨 | 151 이상 | 76 이상 | 빨강 | 외출 자제, KF94 착용 |

- PM10과 PM2.5 중 **더 나쁜 등급**을 측정소의 대표 등급으로 표시합니다.
- 상단 요약 카드에는 **시·도 평균값**을 보여 줍니다.
- 측정값이 비어 있는(`"-"`) 측정소는 "정보없음"으로 처리합니다.

<br>

### 2-4. 화면 구성

```
[로그인 / 회원가입]
        │
        │  로그인 성공
        ▼
[하단 탭 네비게이션]
   │
   ├─ 대기질 탭
   │    ├─ 시·도 선택 칩 (17개)
   │    ├─ 검색창 + 내 동네만 필터 + 정렬
   │    ├─ 시·도 평균 요약 카드 (등급 색상 + 행동 가이드)
   │    └─ 측정소 카드 목록 (등급, PM10/PM2.5, O₃/NO₂, 즐겨찾기 버튼)
   │
   └─ 마이페이지 탭
        ├─ 프로필 (이름, 이메일, 로그아웃)
        └─ 내 동네 목록 (실시간 등급 + 메모 수정 + 삭제)
```

<br>

### 2-5. 기술 구성

| 구분 | 사용 기술 |
|---|---|
| Frontend | Flutter Web (Material 3), Dart |
| 인증 | Firebase Authentication (이메일/비밀번호) |
| 데이터베이스 | Cloud Firestore |
| 외부 데이터 | 공공데이터포털 에어코리아 Open API (JSON) |
| 패키지 | `firebase_core`, `firebase_auth`, `cloud_firestore`, `http`, `google_fonts` |
| 배포 | GitHub Pages (`main` 브랜치 `/docs` 폴더) |

<br>

### 2-6. Firestore 데이터 구조

```
users (collection)
 └─ {uid} (document)                    ← 회원 정보
     ├─ name : "홍길동"
     ├─ email : "kmoonki@hywoman.ac.kr"
     ├─ createdAt : timestamp
     │
     └─ favorites (sub-collection)      ← 내 동네(즐겨찾기)
         └─ {시도_측정소명} (document)    예) "서울_종로구"
             ├─ sido : "서울"
             ├─ stationName : "종로구"
             ├─ memo : "출근길 체크!"
             └─ createdAt : timestamp
```

<br>

### 2-7. 폴더 구조

```
air_dashboard/
├─ lib/
│   └─ main.dart        # 앱 전체 코드 (인증, API, 화면)
├─ web/                 # Flutter Web 템플릿
├─ docs/                # flutter build web 결과물 (GitHub Pages 배포용)
├─ screenshots/         # README용 실행 화면
├─ pubspec.yaml         # 패키지 설정
└─ README.md
```

<br>

### 2-8. 코드 구조 (lib/main.dart)

| 구분 | 클래스 / 함수 | 역할 |
|---|---|---|
| 데이터 | `Station`, `AirApi` | API 응답 파싱, 시·도별 캐시, CORS 우회 요청 |
| 로직 | `Grade`, `gradeOf()` | PM10·PM2.5 수치를 등급·색상·안내 문구로 변환 |
| 화면 | `AuthPage` | 로그인 / 회원가입 |
| 화면 | `HomePage` | 하단 탭 네비게이션 |
| 화면 | `DashboardTab`, `SummaryCard`, `StationCard` | 대기질 조회, 필터, 정렬, 즐겨찾기 |
| 화면 | `MyPage`, `FavTile` | 프로필, 내 동네 목록, 메모 |

<br>

---

## 3. 트러블 슈팅

### 3-1. Firebase 클래스를 찾지 못하는 컴파일 오류

**증상**

- `The getter 'FirebaseAuth' isn't defined`
- `'QuerySnapshot' isn't a type`
- 위와 같은 오류가 수십 개 발생하며 빌드 실패

**원인**

- 프로젝트 생성 직후 실행한 `flutter pub add` 명령이 제대로 적용되지 않았습니다.
- 그래서 `pubspec.yaml`에 Firebase 패키지가 등록되어 있지 않았습니다.

**해결**

- 아래 명령을 다시 실행했습니다.

  ```
  flutter pub add firebase_core firebase_auth cloud_firestore http google_fonts
  ```

- `pubspec.yaml`의 `dependencies`에 5개 패키지가 들어간 것을 직접 확인한 뒤 빌드에 성공했습니다.

<br>

### 3-2. Dart 컴파일러 비정상 종료

**증상**

- `flutter run -d chrome` 실행 시 긴 스택 트레이스와 함께 아래 메시지가 출력되며 실행 실패
- `The Dart compiler exited unexpectedly.`

**원인**

- 이전 빌드 캐시가 꼬인 상태에서 개발용 컴파일러(DDC)가 실패했습니다.

**해결**

- `flutter clean` → `flutter pub get` 순서로 캐시를 정리했습니다.
- `flutter run -d chrome --release`로 배포용 컴파일러(dart2js)를 사용해 실행했습니다.

<br>

### 3-3. TextTheme 타입 충돌 (google_fonts 최신 버전)

**증상**

- `The argument type 'TextTheme' can't be assigned to the parameter type 'TextTheme?'`
- 같은 이름의 타입인데도 서로 맞지 않는다는 오류 발생

**원인**

- 최신 `google_fonts`는 `material_ui` 패키지의 `TextTheme`을 반환합니다.
- 내 코드는 `flutter/material.dart`의 `TextTheme`을 사용하고 있었습니다.
- 이름은 같지만 서로 다른 패키지의 클래스라서 충돌이 났습니다.
- 오류 메시지에 적힌 파일 경로(`material_ui/...` vs `flutter/...`)를 읽고 원인을 찾았습니다.

**해결**

- TextTheme 객체를 통째로 넘기지 않고, **폰트 이름(String)만** 가져와 적용하도록 수정했습니다.

```dart
// 수정 전
textTheme: GoogleFonts.notoSansKrTextTheme(base.textTheme),

// 수정 후
textTheme: base.textTheme.apply(fontFamily: GoogleFonts.notoSansKr().fontFamily),
```

<br>

### 3-4. CORS 정책으로 API 호출 실패 (가장 오래 걸린 문제)

**증상**

- 앱에서 대기질 화면이 계속 로딩만 되다가 아래 오류 표시
- `응답 오류(408): Request Timeout`

**원인 분석**

1. 브라우저 주소창에 API URL을 직접 넣어 호출했습니다.
   → `resultCode: "00"`, 측정소 40곳 데이터가 정상 출력되어 **인증키 문제가 아님**을 확인했습니다.
2. 공공데이터포털 서버가 `Access-Control-Allow-Origin` 헤더를 보내 주지 않습니다.
   → 다른 도메인(웹앱)에서 보낸 요청을 **브라우저가 차단하는 CORS 문제**로 판단했습니다.
3. 처음에는 CORS 프록시를 하나씩 순서대로 시도하도록 만들었습니다.
   → 프록시 서버 하나가 느리면 전체가 타임아웃되는 문제가 있었습니다.

**해결**

- 직접 호출과 CORS 프록시 4곳에 **동시에 요청**하도록 바꿨습니다.
- `Completer`를 사용해 **가장 먼저 성공한 응답**만 사용합니다.
- 모두 실패할 때만 에러 화면과 "다시 시도" 버튼을 보여 줍니다.
- 같은 시·도를 다시 누르면 메모리 캐시를 사용해 불필요한 재요청을 줄였습니다.

```dart
for (final u in candidates) {
  _get(u).then((body) {
    // 가장 빠른 응답 채택
    if (!completer.isCompleted) completer.complete(body);
  }).catchError((e) {
    // 전부 실패하면 completeError
  });
}
```

<br>

### 3-5. 인증키 이중 인코딩 방지

**문제 예방**

- 공공데이터포털 키를 문자열로 URL에 직접 이어 붙이면 `+`, `/`, `=` 같은 문자가 두 번 인코딩될 수 있습니다.
- 이 경우 `SERVICE_KEY_IS_NOT_REGISTERED_ERROR`가 발생합니다.

**해결**

- **Decoding 키**를 사용했습니다.
- `Uri.https()`의 쿼리 파라미터 맵으로 전달해 인코딩이 **정확히 한 번만** 되도록 했습니다.

<br>

### 3-6. GitHub Pages 빈 화면 / 404 예방

**문제 예방**

- Flutter Web의 기본 `base href`는 `/`입니다.
- 그대로 `사용자명.github.io/레포명/`에 올리면 JS 파일 경로를 찾지 못해 흰 화면이 뜹니다.

**해결**

- 아래 명령으로 레포 이름에 맞춰 빌드했습니다.

  ```
  flutter build web --release --base-href /air-dashboard/
  ```

- 빌드 결과물을 `docs/` 폴더에 복사하고, **main 브랜치의 /docs**를 Pages 소스로 지정했습니다.
- 시크릿 창(비로그인 브라우저)에서도 정상 접속되는 것을 확인했습니다.

<br>

---

## 4. 회고

### 4-1. 배운 점

**문제를 쪼개서 확인하는 방법**

- API가 안 될 때 코드를 바로 의심하지 않았습니다.
- 브라우저 주소창으로 API를 직접 호출해 "키는 정상 → 브라우저 정책(CORS) 문제"라고 원인을 좁혔습니다.
- 이 과정이 문제 해결의 핵심이었습니다.

**AI가 만든 코드도 직접 검증해야 한다는 것**

- AI가 만들어 준 코드도 패키지 버전이 바뀌면 그대로 동작하지 않았습니다.
- 오류 메시지의 파일 경로를 읽고, 두 `TextTheme`이 서로 다른 패키지에서 왔다는 원인을 직접 찾아 수정했습니다.

**데이터를 "보여 주는 방식"의 중요성**

- 숫자 데이터를 색상, 이모지, 행동 문구로 바꾸는 것만으로도 정보를 훨씬 빠르게 이해할 수 있었습니다.
- UX/UI 관점에서 같은 데이터라도 표현 방식이 사용성을 크게 바꾼다는 것을 배웠습니다.

<br>

### 4-2. 개선하고 싶은 점

**프록시 의존 제거**

- 무료 CORS 프록시는 언제든 느려지거나 막힐 수 있습니다.
- Firebase Cloud Functions로 직접 중계 서버를 만들고, 인증키도 서버 쪽에 숨기고 싶습니다.

**위치 기반 자동 선택**

- 브라우저 위치 정보로 가장 가까운 측정소를 자동으로 보여 주고 싶습니다.

**시간대별 그래프**

- 측정소 상세 화면에 24시간 미세먼지 추이 차트를 추가하고 싶습니다.

**보안 규칙 강화**

- 현재 테스트 모드인 Firestore 규칙을 "본인 uid 문서만 읽기·쓰기 가능"으로 바꿀 계획입니다.

```
match /users/{uid}/{document=**} {
  allow read, write: if request.auth != null && request.auth.uid == uid;
}
```

<br>

---

## 채점용 테스트 계정

| 항목 | 값 |
|---|---|
| ID (이메일) | kmoonki@hywoman.ac.kr |
| PW | 123456 |
| 이름 | 홍길동 |

<br>

## 로컬 실행 방법

```bash
flutter pub get
flutter run -d chrome --release
```

<br>

## 데이터 출처

- 공공데이터포털 : 한국환경공단_에어코리아_대기오염정보 (https://www.data.go.kr)
- 측정 데이터는 실시간 관측 자료로, 기기 점검 등으로 일부 값이 누락될 수 있습니다.