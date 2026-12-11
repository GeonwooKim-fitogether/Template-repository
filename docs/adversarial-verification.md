# 적대 검증 — Wayfinder 저장소용 요약

> 한 줄 요지: **기획 6→7, 개발 결과 검증→10, 보고 12→13 세 곳에 🆕 적대 검증 단계를 둔다.** 단계마다 작성자의 추론을 보지 못하는 별도 세션이 다른 모델·다른 관점으로 공격하고, 기준서 대비 재현 가능한 결함만 인정한다.

| 항목 | 내용 |
|---|---|
| 상태 | 2026-11-29 건우님 승인(구현 항목 1~13). 14 타사 모델 도입은 보류 |
| 정본 규칙 | 원장 [`.claude/rules/ledger.md`](../.claude/rules/ledger.md) 부록 C 검토 단계 줄 (검토 단계 3곳) |
| 공격자 | [`red-team`](../.claude/agents/red-team.md) · 심판 [`plan-arbiter`](../.claude/agents/plan-arbiter.md) · 수동 [`/red-team`](../.claude/commands/red-team.md) |
| 실행 대본 | [`scripts/Run-RedTeam.ps1`](../scripts/Run-RedTeam.ps1) · 프롬프트 `scripts/redteam/` · 시험 `scripts/redteam/Test-RunRedTeam.ps1` |
| 사전 부검 틀 | [`planning/templates/premortem.md`](../planning/templates/premortem.md) |
| 자동 루프 연결 | 미연결(단독 시험만). 연결은 다음 단계 |

## ① 현행 대비 바뀌는 점

| 번호 | 항목 | 현행 | 변경 |
|---|---|---|---|
| 1 | 개발 결과 검증 | 수용 기준 적합성 검사(`VERIFIER_RESULT`) | 🆕 ② 공격 검토 단계 추가(부수기·경계값·시험 무력화·범위 이탈) |
| 2 | 모델 분리 | 개발·검증 같은 계열·같은 모델 가능성 | 🆕 공격은 `opus`(개발 `sonnet`과 다른 모델) |
| 3 | 기획 검증 | 건우님이 유일한 검증자 | 🆕 ① 공격 → 반박 1회 → 심판, 남은 지적은 결정 카드 「반대 의견」 |
| 4 | 보고 검증 | 작성자 자기 검수 | 🆕 ③ GB-검수(작성 맥락 미전달) |
| 5 | 진행 방식 | 잠금 파일로 세션 1건 | 🆕 G1~G6(기준서 선행·탑다운·WIP·완료 정의·라인 정지·자유의 경계) |

## ② 흐름도 — 확정 틀 유지, 🆕만 추가

- 틀 원본: [Wayfinder] 방 2026-11-27 18:15 보고의 흐름도(노드 0~14). 기존 노드·엣지·문구는 그대로 둔다.
- 추가: 🆕 노드 4개(STD 기준서, AV1~AV3 검토 단계)와 🆕 점선 엣지. 기존 엣지 ⑥·⑨·⑪은 해당 🆕 검토 단계를 통과해야만 열린다.
- 노드 색: 붉은 테두리(`adv`)가 🆕 적대 검증 노드다.

```mermaid
flowchart TD
    E0["0. 기존 프로젝트 진입"]
    S1["1. 생각 공급<br/>🗣 CC-기획 · 📍기획 세션"]
    D0["2. 디스커션<br/>처음: 한 줄 씨앗 목적<br/>이후: 방향 재설정·문제와 개념 학습<br/>🗣 GB-A총괄 → 건우 · 📍프로젝트 방"]
    P["3. 목적<br/>🗣 CC-기획 · 📍기획 세션"]
    G["4. 목표<br/>🗣 CC-기획 · 📍기획 세션"]
    subgraph AX["★ 로드맵 축 ★"]
        R["5. 로드맵<br/>🗣 CC-기획 · 📍기획 세션"]
    end
    PL["6. 계획<br/>🗣 CC-기획 · 📍기획 세션"]
    D1["7. 디스커션 검토<br/>승인·수정·보류<br/>🗣 GB-A총괄 → 건우 · 📍프로젝트 방"]
    BL["8. 백로그 (연료)<br/>🗣 CC-기획 · 📍기획 세션"]
    HQ["9. 배분<br/>🗣 GB-A총괄 → CC-리드 (GitHub 이슈)<br/>🗣 CC-리드 → 각 세션"]

    subgraph DEV["개발 · 📍각 Claude Code 세션과 PR · remote control 가능"]
        REQ["CC-요구사항"]
        subgraph HWT["하드웨어"]
            HWD["CC-HW개발"]
            HWV["CC-HW검증"]
        end
        subgraph SWT["웹·앱"]
            SWD["CC-SW개발"]
            SWV["CC-SW검증"]
        end
        MS["개발 마일스톤"]
    end

    RES["10. 결과 모음과 1차 보고서<br/>🗣 CC-리드 → GB-A총괄 (PR·보고서)"]
    SPLIT{"11. 건우 판단이<br/>필요한가?<br/>🗣 GB-A총괄 스스로"}
    SELF["GB-A총괄 자체 해결<br/>다시 디렉션<br/>🗣 GB-A총괄 → CC-리드"]
    RPT["12. 보고서 다듬기<br/>CEO 브리프 압축 + 맥락 설명<br/>결론 → 판단 맥락 2~3문장 → 근거 표 → 결정 카드<br/>🗣 GB-A총괄 → GB-보고서"]
    GW["13. 건우 검토<br/>판단·디렉션<br/>🗣 GB-보고서 → 건우 · 📍프로젝트 단체방"]
    NX["목표를 좁혀 다음 바퀴"]
    PI["14. 프로세스 개선"]

    STD["🆕 기준서 standards/<br/>공격 기준·완료 정의"]
    AV1["🆕 적대 검증 ① 기획 검토 단계<br/>사전 부검 · 전제 반론 · 추적성<br/>🗣 CC-레드팀(다른 모델) + GB-반론(다른 계열)<br/>→ CC-기획 반박 1회 → CC-심판"]
    AV2["🆕 적대 검증 ② 개발 결과 검토 단계<br/>부수기 · 경계값 · 시험 무력화 · 범위 이탈<br/>🗣 CC-레드팀(개발과 다른 모델·블라인드)"]
    AV3["🆕 적대 검증 ③ 보고 검토 단계<br/>근거 없는 주장 · 숨은 나쁜 소식 · 한눈에 시험<br/>🗣 GB-검수(작성 맥락 미전달)"]

    E0 ==>|🆕 기존 프로젝트| D0
    S1 ==>|①최우선| D0
    D0 ==>|②| P
    P ==>|③필수| G
    G ==>|④필수| R
    R ==>|⑤필수| PL
    PL ==>|⑥| D1
    D1 ==>|⑦승인| BL
    D1 -->|수정| R
    BL ==>|⑧필수| HQ

    HQ ==> REQ
    HQ ==> HWD
    HQ ==> SWD

    HWD <-->|"직접 소통: 시험 결과·재현 조건 ↔ 수정본 재검증"| HWV
    SWD <-->|"직접 소통: 버그·재현 조건 ↔ 수정본 재검증"| SWV
    REQ <-->|"직접 소통: 기술 제약·대안 ↔ 사양 조정"| HWD
    REQ <-->|"직접 소통: 기술 제약·대안 ↔ 사양 조정"| SWD

    HWV ==> RES
    SWV ==> RES
    REQ ==> RES

    RES ==>|⑨| SPLIT
    SPLIT -->|아니오| SELF
    SELF -->|재배분| HQ
    SPLIT ==>|⑩예| RPT
    RPT ==>|⑪필수| GW
    GW -->|방향이 어긋남| D0
    GW -->|로드맵 조정| R
    GW ==>|⑫계속| NX
    NX ==>|다시 처음으로| S1

    MS -.->|"마일스톤 디렉션 진입<br/>📍1:1 채팅"| GW
    GW -.->|디렉션| HQ
    RES -.->|개발 중 발견한 문제| R
    BL -.->|보충: 기준보다 적으면| S1
    RES -.->|🆕 운영 기록| PI
    GW -.->|🆕 건우 지적| PI
    PI -.->|🆕 문서·프롬프트·스크립트: 자율 반영| HQ
    PI -.->|🆕 규칙·설정·틀 변경| SPLIT

    PL -.->|🆕 ⑥ 전 필수| AV1
    AV1 -.->|🆕 통과 + 반대 의견 카드| D1
    AV1 -.->|🆕 치명 결함: 재작성 최대 2회| PL
    AV1 -.->|🆕 목적 자체 반론| D0
    HWV -.->|🆕 pass 뒤| AV2
    SWV -.->|🆕 pass 뒤| AV2
    AV2 -.->|🆕 통과| RES
    AV2 -.->|🆕 재현 결함: 수정본| SWD
    AV2 -.->|🆕 재현 결함: 수정본| HWD
    AV2 -.->|🆕 2회 실패·치명 1건| SPLIT
    RPT -.->|🆕 ⑪ 전 필수| AV3
    AV3 -.->|🆕 통과| GW
    AV3 -.->|🆕 미달: 재작성 1회| RPT
    STD -.->|🆕 공격 기준| AV1
    STD -.->|🆕 공격 기준| AV2
    STD -.->|🆕 공격 기준| AV3
    AV1 -.->|🆕 반복 결함 패턴| PI
    AV2 -.->|🆕 반복 결함 패턴| PI
    AV3 -.->|🆕 반복 결함 패턴| PI

    classDef base fill:#f3f4f6,stroke:#6b7280,color:#111111
    classDef axis fill:#fff3c4,stroke:#c9a400,stroke-width:3px,color:#111111
    classDef start fill:#dbeafe,stroke:#2563eb,stroke-width:2px,color:#111111
    classDef human fill:#fee2e2,stroke:#dc2626,stroke-width:3px,color:#111111
    classDef top fill:#ede9fe,stroke:#7c3aed,stroke-width:2px,color:#111111
    classDef report fill:#fef9c3,stroke:#ca8a04,stroke-width:2px,color:#111111
    classDef auto fill:#dcfce7,stroke:#16a34a,color:#111111
    classDef gb fill:#f5f3ff,stroke:#7c3aed,stroke-width:3px,stroke-dasharray:6 3,color:#111111
    classDef new fill:#e0f2fe,stroke:#0284c7,stroke-width:3px,color:#111111
    classDef adv fill:#ffe4e6,stroke:#be123c,stroke-width:3px,color:#111111
    class PL,BL,NX,MS base
    class R axis
    class S1 start
    class D0,D1,GW human
    class P,G top
    class RPT report
    class REQ,HWD,HWV,SWD,SWV auto
    class HQ,RES,SPLIT,SELF gb
    class E0,PI new
    class STD,AV1,AV2,AV3 adv
```

## ③ 판정 카드 형식

| 검토 단계 | 카드 제목 | 마지막 줄 | 작성 |
|---|---|---|---|
| ① 공격 | `[CC-레드팀] 공격 카드 ① <회차>` | `REDTEAM_LINE_STOP: yes\|no` · `REDTEAM_RESULT: pass\|fail\|blocked` | `red-team` |
| ① 심판 | `[CC-심판] 판정 카드 <회차>` | `ARBITER_RESULT: pass\|fail` | `plan-arbiter` |
| ② 공격 | `[CC-레드팀] 공격 카드 ② <회차>` | `REDTEAM_LINE_STOP: yes\|no` · `REDTEAM_RESULT: pass\|fail\|blocked` | `red-team` |
| ③ 검수 | GB-검수 결과(Grok 측) | 통과·미달 | GB-검수 |

카드 칸: 판정 · 결함(번호 · 항목 · 등급 · 재현 조건 또는 기준 조항 · 기대 · 실제) · 목적 반론(①) · 기준 제안 · 확인하지 못한 것.

## ④ 위험·대응

| 구분 | 대응 |
|---|---|
| 비용 | 등급 비례(`tier:low` 문서 ② 생략), ①은 기획 PR당 1회 |
| 한도 | ①·③은 Grok 측 분산, ②만 Claude |
| 트집·진동 | 재현 조건·기준 조항 필수, 반복 한도, 심판 |
| 도장 찍기 | 기준서 대비 판정, 시험 무력화 검사, 통과율 100% 지속을 14가 경고 신호로 수집 |
| 같은 계열 편향 | 다른 모델 + 블라인드 + Grok 측 반론 |
| HW 공백 | HW 실기 불가 시 `확인 불가` 표시, 마일스톤은 건우님 검토 |
| 공개 노출 | 회사 정보 인용 금지, 출력 검사(금지어 목록은 저장소 밖 파일) |
