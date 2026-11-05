import Foundation

/// 섯다 규칙. 좌석 수가 2–4로 바뀌므로 `Game` 규약을 따르지 않는 값 엔진이고, 섞기는 상태 안의 씨앗 난수로 해서
/// 같은 씨앗·같은 수열이면 늘 같은 판이 된다(20b 서버가 같은 엔진의 기준 수열로 맞춘다).
public enum Seotda {
    public static let id = "seotda"
    public static let rulesVersion = 1

    /// 1–10월 각 2장. 광·열끗과 띠(8월은 피)로 맞고와 같은 그림을 쓴다.
    public static let deck: [HwatuCard] = [
        .m01Gwang, .m01Hongdan, .m02Yeol, .m02Hongdan, .m03Gwang, .m03Hongdan, .m04Yeol, .m04Chodan,
        .m05Yeol, .m05Chodan, .m06Yeol, .m06Cheongdan, .m07Yeol, .m07Chodan, .m08Gwang, .m08Pi1,
        .m09Yeol, .m09Cheongdan, .m10Yeol, .m10Cheongdan
    ]
}
