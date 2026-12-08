import Foundation

/// Bundled Hentai-Park `apiVersion: 2` JS runtime (raw-deflate compressed Base64) + offline catalog of 85 media sources.
enum ParkRuntimeBundle {
    static let defaultRepoIndexURL = "https://raw.githubusercontent.com/twobirdsfly/Hentai-Park/main/assets/sources/index.json"
    static let defaultRepoRawBaseURL = "https://raw.githubusercontent.com/twobirdsfly/Hentai-Park/main/assets/sources"
    static let bundledAPIVersion = 2

    static let runtimeScript: String = {
        guard let compressed = Data(base64Encoded: compressedRuntimeBase64, options: .ignoreUnknownCharacters),
              let raw = try? (compressed as NSData).decompressed(using: .zlib) as Data,
              let text = String(data: raw, encoding: .utf8) else {
            return ""
        }
        return text
    }()

    private static let compressedRuntimeBase64: String = """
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
hty62nfJLIg7x0b/B8s2l0HOWZ+oTIyPa8Em9/qNBiRmAdJfGdOq6R2jm4P/pLljz0ct4Hvnx8qd9vLGdzrh8sZquNjZWI6WtKBC
1Vpw1PESwpFVZEZUZDHdd9NkwchLL70OfPOpJw6MH5IxoHyn575/bGH90MB/PJN4YDA1tWEnHRxM+dPWOLkjnpyV8J8HSIsxgH1A
WhbSmZN9A92usClatd+PGqacJaJ2b+lJvFYMr/UQVvrtMKkHnbCcozjCMqZohZc7ctlkik+I6svc+BybAhAQLXiwY4JhoLUumrsp
SA6bDYVJ7CUjcDNgSYPQUHMVNhLRu35o/Kkn/Ee8+h7PfD90PDqKS62Xf79Xmu/Ot9UV2okICFRCxnA10ueNoqnepIczmXoMa5JY
C7Uew2r4f0zEbVFGOtJiKW/vH9ko9PmloUx66sAauSpJD9a8JgRqpcqpQ6sGoeYU9OJF+7hIgezYR0edGSMgmJLAUS0IPOTG7vzl
+5sf/s7cUgNur4RrBrSS+lZTPIBQHAwk2goMxqx1WRKET6AjmuhK5TmotpBzBztnX7ku4JHS9GDM2DC1SFPmik06t79KEPEWe3FQ
5vu/7H1tht4MvBCloUd6y0wHeCVITtE8y+Yls71U/vDFcG+gJ1Eg6SZhb+rSxZOjT5Z2u482p5blLnKnZuiquc7feFrXRldXV0dp
r4GD494beRPDIu41NvDG27ffu/fn6/e///3ttz7afP297bfeY0i/d+dnm9+98eWddzbfuLV548PNm29vv/3y1r/8duvGx9tvfSJo
Dv73zi/vX7++eePft/74xs7vbmz+/CPWH0vr99+9vvPbF3Xe/Y9f3bn1IuqfP/v0/hcvb39wc+fmh1s3frL5g4+2rr/Iqmzs5vM3
791+DTre+tkXm3fe2Pz1v2/97HUPOa5aym6l/SheTX1k2DTUqpBgn7KvWh8SG5qQcrmI7YtdFQGpOjL6F+KifaVK8a2RpN2UjHGI
bfmUYbhhcsWpfsoFvbhq5E0ZiqxJ24jC/KlErWO9Xtjq9MjYyhLk8rTqLNWJeYWy+qjIbmTWBa8x5DrTU9mG2YfdAekfs+YcSvCx
eraoKC5NoUaDtiZHho4dLsHLXQ9TIt7DGK3V0CAzsEab0l2tEzaut7WY6BgaZOl2UW1cjcxUMkYIGgEVKSQAfP3cWu6m7WXZvuKi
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
"""

    static let bundledSources: [HentaiParkSourceEntry] = [
        HentaiParkSourceEntry(key: "hentaiasmr", name: "Hentai ASMR", version: "0.0.4", type: "voice", category: "asmr", file: "hentaiasmr.js", description: "中文配音与汉化同人音声，支持多轨字幕"),
        HentaiParkSourceEntry(key: "asmrhoney", name: "ASMRHoney", version: "0.0.5", type: "voice", category: "asmr", file: "asmrhoney.js", description: "中文与多语 ASMR 音视频，支持创作者和标签筛选"),
        HentaiParkSourceEntry(key: "literotica_audio", name: "Literotica Audio", version: "0.0.3", type: "voice", category: "asmr", file: "literotica_audio.js", description: "英语原创音声与有声故事，支持排行和搜索"),
        HentaiParkSourceEntry(key: "jasmr", name: "JASMR", version: "0.0.3", type: "voice", category: "asmr", file: "jasmr.js", description: "日语同人音声与视频，外挂字幕暂不可用"),
        HentaiParkSourceEntry(key: "asmrgay", name: "ASMR Gay", version: "0.0.4", type: "voice", category: "asmr", file: "asmrgay.js", description: "中文及汉化音声归档，支持多层目录与搜索"),
        HentaiParkSourceEntry(key: "asmrmoon", name: "ASMR Moon", version: "0.0.4", type: "voice", category: "asmr", file: "asmrmoon.js", description: "中文、日韩与英语音声归档，支持多层目录与搜索"),
        HentaiParkSourceEntry(key: "eroasmr", name: "EroASMR", version: "0.0.4", type: "video", category: "asmr", file: "eroasmr.js", description: "真人 ASMR 视频，支持浏览和搜索"),
        HentaiParkSourceEntry(key: "feedheiliao", name: "黑料网", version: "0.0.11", type: "article", category: "feed", file: "feedheiliao.js", description: "吃瓜图文，支持分类、标签、搜索与视频"),
        HentaiParkSourceEntry(key: "feedmrds", name: "每日大赛", version: "0.0.11", type: "article", category: "feed", file: "feedmrds.js", description: "吃瓜图文，支持分类、标签、搜索与视频"),
        HentaiParkSourceEntry(key: "feed51cg", name: "51吃瓜网", version: "0.0.11", type: "article", category: "feed", file: "feed51cg.js", description: "吃瓜图文，支持分类、标签、搜索与视频"),
        HentaiParkSourceEntry(key: "pixibb", name: "PixiBB", version: "0.0.7", type: "comic", category: "gallery", file: "pixibb.js", description: "Cosplay 与写真图集，支持推荐、分类与搜索"),
        HentaiParkSourceEntry(key: "xiuren", name: "秀人网", version: "0.0.9", type: "comic", category: "gallery", file: "xiuren.js", description: "工作室写真图集，支持热门、模特搜索与整套阅读"),
        HentaiParkSourceEntry(key: "pornpics", name: "PornPics", version: "0.0.12", type: "comic", category: "gallery", file: "pornpics.js", description: "国际写真图集，支持评分榜、热门、搜索与整套原图阅读"),
        HentaiParkSourceEntry(key: "cosplaytele", name: "CosplayTele", version: "0.0.7", type: "comic", category: "gallery", file: "cosplaytele.js", description: "Cosplay 写真图集，支持热门、角色搜索与整套阅读"),
        HentaiParkSourceEntry(key: "nudecosplay", name: "NudeCosplay", version: "0.0.7", type: "comic", category: "gallery", file: "nudecosplay.js", description: "Cosplay 写真图集，支持总热门、月热门与周热门"),
        HentaiParkSourceEntry(key: "danbooru", name: "Danbooru", version: "0.0.9", type: "comic", category: "illustration", file: "danbooru.js", description: "二次元图片图集，保留站内安全、擦边与 R18 分级"),
        HentaiParkSourceEntry(key: "yandere", name: "yande.re", version: "0.0.11", type: "comic", category: "illustration", file: "yandere.js", description: "成人插画图库，支持评分排序、搜索与原图"),
        HentaiParkSourceEntry(key: "gelbooru", name: "Gelbooru", version: "0.0.11", type: "comic", category: "illustration", file: "gelbooru.js", description: "成人美图画廊，支持评分排序、搜索与原图"),
        HentaiParkSourceEntry(key: "ehentai", name: "E-Hentai", version: "0.0.23", type: "comic", category: "doujin", file: "ehentai.js", description: "历史最悠久的画廊站，标签体系完善；登录后可切换里站 ExHentai"),
        HentaiParkSourceEntry(key: "jm", name: "禁漫天堂", version: "0.0.14", type: "comic", category: "doujin", file: "jm.js", description: "中文本子与韩漫资源丰富，支持连载分话、自动切换线路与图片还原"),
        HentaiParkSourceEntry(key: "nhentai", name: "nhentai", version: "0.0.14", type: "comic", category: "doujin", file: "nhentai.js", description: "海量同人志，官方 API，支持标签语法与语言过滤"),
        HentaiParkSourceEntry(key: "wnacg", name: "绅士漫画", version: "0.0.9", type: "comic", category: "doujin", file: "wnacg.js", description: "汉化漫画与图集，支持多话合集和自动切换线路"),
        HentaiParkSourceEntry(key: "pica", name: "哔咔漫画", version: "0.0.14", type: "comic", category: "doujin", file: "pica.js", description: "分区丰富的老牌漫画社区，支持多话连载（需要账号）"),
        HentaiParkSourceEntry(key: "hanime1", name: "Hanime1", version: "0.0.12", type: "video", category: "anime", file: "hanime1.js", description: "里番、泡面番与 3D 动画，支持多清晰度在线播放与下载"),
        HentaiParkSourceEntry(key: "hanime", name: "Hanime.tv", version: "0.0.11", type: "video", category: "anime", file: "hanime.js", description: "里番目录、排行与搜索；支持应用内多清晰度播放"),
        HentaiParkSourceEntry(key: "rule34video", name: "Rule34Video", version: "0.0.12", type: "video", category: "anime", file: "rule34video.js", description: "同人动画与游戏角色短片，支持评分榜、搜索和多清晰度 MP4"),
        HentaiParkSourceEntry(key: "iwara", name: "Iwara", version: "0.0.6", type: "video", category: "anime", file: "iwara.js", description: "动画与创作视频，支持搜索、分级与多清晰度播放"),
        HentaiParkSourceEntry(key: "hentaihaven", name: "HentaiHaven", version: "0.0.6", type: "video", category: "anime", file: "hentaihaven.js", description: "里番目录、搜索与 HLS 播放"),
        HentaiParkSourceEntry(key: "missav", name: "MissAV", version: "0.0.14", type: "video", category: "jav", file: "missav.js", description: "真人成人视频，支持多清晰度播放与安卓离线下载"),
        HentaiParkSourceEntry(key: "jable", name: "JableTV", version: "0.0.10", type: "video", category: "jav", file: "jable.js", description: "JAV 视频，支持热门、搜索与 HLS 播放"),
        HentaiParkSourceEntry(key: "av123", name: "123AV", version: "0.0.14", type: "video", category: "jav", file: "av123.js", description: "JAV 视频，支持推荐、热门、搜索与 HLS 播放"),
        HentaiParkSourceEntry(key: "supjav", name: "SupJav", version: "0.0.12", type: "video", category: "jav", file: "supjav.js", description: "JAV 视频，支持热门、搜索与多线路播放"),
        HentaiParkSourceEntry(key: "pornhub", name: "Pornhub", version: "0.0.14", type: "video", category: "adult", file: "pornhub.js", description: "综合成人视频，支持推荐、搜索和多清晰度播放"),
        HentaiParkSourceEntry(key: "xvideos", name: "XVideos", version: "0.0.13", type: "video", category: "adult", file: "xvideos.js", description: "综合成人视频，支持排行、搜索和高清播放"),
        HentaiParkSourceEntry(key: "xhamster", name: "xHamster", version: "0.0.3", type: "video", category: "adult", file: "xhamster.js", description: "综合成人视频，支持推荐、搜索和多清晰度播放"),
        HentaiParkSourceEntry(key: "porn91", name: "91视频", version: "0.0.13", type: "video", category: "adult", file: "porn91.js", description: "成人视频社区，支持推荐、搜索和原画播放"),
        HentaiParkSourceEntry(key: "spankbang", name: "SpankBang", version: "0.0.12", type: "video", category: "adult", file: "spankbang.js", description: "综合成人视频，支持推荐、搜索与多清晰度MP4；可能需浏览器确认"),
        HentaiParkSourceEntry(key: "eporner", name: "Eporner", version: "0.0.12", type: "video", category: "adult", file: "eporner.js", description: "成人视频目录、搜索与多清晰度 MP4"),
        HentaiParkSourceEntry(key: "thumbzilla", name: "Thumbzilla", version: "0.0.12", type: "video", category: "adult", file: "thumbzilla.js", description: "成人视频，支持热门、搜索和多清晰度 MP4 播放"),
        HentaiParkSourceEntry(key: "ixxx", name: "iXXX", version: "0.0.20", type: "video", category: "adult", file: "ixxx.js", description: "综合成人视频搜索，常见来源优先原生播放，其他来源使用网页播放"),
        HentaiParkSourceEntry(key: "tubesafari", name: "TubeSafari", version: "0.0.11", type: "video", category: "adult", file: "tubesafari.js", description: "综合成人视频搜索，常见来源优先原生播放，其他来源使用网页播放"),
        HentaiParkSourceEntry(key: "rouvideo", name: "肉视频", version: "0.0.3", type: "video", category: "adult", file: "rouvideo.js", description: "成人视频库，支持分类、搜索与原生 HLS 播放"),
        HentaiParkSourceEntry(key: "tikporn", name: "Tik.porn", version: "0.0.10", type: "video", category: "shortvideo", file: "tikporn.js", description: "竖屏短视频推荐，支持连续播放和搜索"),
        HentaiParkSourceEntry(key: "fyptt", name: "Fyptt", version: "0.0.8", type: "video", category: "shortvideo", file: "fyptt.js", description: "竖屏短视频，支持连续播放和搜索"),
        HentaiParkSourceEntry(key: "soop_shortvideo", name: "SOOP 短视频", version: "0.0.8", type: "video", category: "shortvideo", file: "soop_shortvideo.js", description: "韩国性感舞蹈与比基尼短视频，按原站标签筛选"),
        HentaiParkSourceEntry(key: "shorties", name: "Pornhub Shorties", version: "0.0.10", type: "video", category: "shortvideo", file: "shorties.js", description: "竖屏短视频推荐，上下滑动连续播放"),
        HentaiParkSourceEntry(key: "swag_shortvideo", name: "SWAG 短视频", version: "0.0.7", type: "video", category: "shortvideo", file: "swag_shortvideo.js", description: "台湾与日本成人短视频，支持原生播放"),
        HentaiParkSourceEntry(key: "popkontv_shortvideo", name: "PopkonTV 短视频", version: "0.0.6", type: "video", category: "shortvideo", file: "popkontv_shortvideo.js", description: "韩国主播短视频，支持推荐、分页与 MP4 播放"),
        HentaiParkSourceEntry(key: "redgifs", name: "RedGifs", version: "0.0.6", type: "video", category: "shortvideo", file: "redgifs.js", description: "短视频热门、搜索与 MP4 播放"),
        HentaiParkSourceEntry(key: "fansly", name: "Fansly", version: "0.0.14", type: "video", category: "shortvideo", file: "fansly.js", description: "匿名可看公开短视频；敏感内容需登录"),
        HentaiParkSourceEntry(key: "huangdou", name: "黄豆短剧", version: "0.0.13", type: "video", category: "aiDrama", file: "huangdou.js", description: "AI短剧与漫剧，支持分类、排行、搜索和分集播放"),
        HentaiParkSourceEntry(key: "drama91", name: "91短剧", version: "0.0.13", type: "video", category: "aiDrama", file: "drama91.js", description: "AI短剧、漫剧与视频，支持推荐、分类、搜索和分集播放"),
        HentaiParkSourceEntry(key: "huangguo", name: "黄果短剧", version: "0.0.16", type: "video", category: "aiDrama", file: "huangguo.js", description: "AI短剧与漫剧，支持分类、排行、搜索和分集播放"),
        HentaiParkSourceEntry(key: "rouvideo-drama", name: "肉视频短剧", version: "0.0.3", type: "video", category: "aiDrama", file: "rouvideo-drama.js", description: "AI短剧，支持推荐、搜索和分集播放"),
        HentaiParkSourceEntry(key: "koreanbj_recording", name: "KoreanBJ.club 录播", version: "0.0.8", type: "video", category: "recording", file: "koreanbj_recording.js", description: "韩国主播录播，支持热门、分页、搜索与原生播放"),
        HentaiParkSourceEntry(key: "soop_recording", name: "SOOP 录播", version: "0.0.8", type: "video", category: "recording", file: "soop_recording.js", description: "韩国性感舞蹈与比基尼录播，按原站标签筛选"),
        HentaiParkSourceEntry(key: "popkontv_recording", name: "PopkonTV 录播", version: "0.0.6", type: "video", category: "recording", file: "popkontv_recording.js", description: "韩国主播录播，支持推荐、分页与 MP4 播放"),
        HentaiParkSourceEntry(key: "camwhoresbay_recording", name: "CamwhoresBay 亚洲录播", version: "0.0.6", type: "video", category: "recording", file: "camwhoresbay_recording.js", description: "韩国、日本与中国主播录播，支持搜索和 MP4 播放"),
        HentaiParkSourceEntry(key: "stripchat_asia", name: "Stripchat 亚洲直播", version: "0.0.8", type: "video", category: "live", file: "stripchat_asia.js", description: "中国与亚洲公开直播间"),
        HentaiParkSourceEntry(key: "cam4", name: "CAM4", version: "0.0.10", type: "video", category: "live", file: "cam4.js", description: "公开直播间"),
        HentaiParkSourceEntry(key: "soop", name: "SOOP", version: "0.0.7", type: "video", category: "live", file: "soop.js", description: "韩国性感舞蹈与比基尼直播，按原站标签筛选"),
        HentaiParkSourceEntry(key: "xlovecam", name: "XloveCam", version: "0.0.9", type: "video", category: "live", file: "xlovecam.js", description: "公开直播间"),
        HentaiParkSourceEntry(key: "sinparty", name: "SinParty", version: "0.0.7", type: "video", category: "live", file: "sinparty.js", description: "自营公开直播间"),
        HentaiParkSourceEntry(key: "pixiv", name: "Pixiv", version: "0.0.15", type: "comic", category: "other", file: "pixiv.js", description: "插画与漫画社区，支持个性化推荐、排行、搜索和多页原图阅读"),
        HentaiParkSourceEntry(key: "reddit", name: "红迪", version: "0.0.17", type: "comic", category: "other", file: "reddit.js", description: "创作社区推荐、r/社区浏览与已加入社区"),
        HentaiParkSourceEntry(key: "x", name: "推特（X）", version: "0.0.26", type: "video", category: "other", file: "x.js", description: "登录后浏览推荐、关注博主与查看已关注列表"),
        HentaiParkSourceEntry(key: "myfans", name: "myfans.jp", version: "0.0.13", type: "comic", category: "other", file: "myfans.js", description: "创作者订阅，公开图片、视频及视频预览"),
        HentaiParkSourceEntry(key: "fanbox", name: "pixivFANBOX", version: "0.0.8", type: "comic", category: "other", file: "fanbox.js", description: "创作者订阅，公开目录与封面预览"),
        HentaiParkSourceEntry(key: "telegram", name: "电报", version: "0.0.13", type: "video", category: "other", file: "telegram.js", description: "频道订阅，公开预览与已有授权会话访问"),
        HentaiParkSourceEntry(key: "cool18", name: "禁忌书屋", version: "0.0.11", type: "novel", category: "novel", file: "cool18.js", description: "禁忌书屋小说版，支持精华、热帖、搜索与正文阅读"),
        HentaiParkSourceEntry(key: "book18", name: "色文网", version: "0.0.12", type: "novel", category: "novel", file: "book18.js", description: "中文长篇与短篇小说，支持推荐、搜索、目录和正文阅读"),
        HentaiParkSourceEntry(key: "canovel", name: "CA情色小说", version: "0.0.10", type: "novel", category: "novel", file: "canovel.js", description: "中文短篇与分篇小说，支持搜索和正文阅读"),
        HentaiParkSourceEntry(key: "story69", name: "69成人小说网", version: "0.0.9", type: "novel", category: "novel", file: "story69.js", description: "中文短篇小说，支持最新与分类阅读；站点无有效搜索"),
        HentaiParkSourceEntry(key: "literotica", name: "Literotica", version: "0.0.10", type: "novel", category: "novel", file: "literotica.js", description: "英文小说与系列故事，支持排行、搜索和完整正文分页"),
        HentaiParkSourceEntry(key: "lushstories", name: "Lush Stories", version: "0.0.9", type: "novel", category: "novel", file: "lushstories.js", description: "英文小说社区，支持推荐、搜索与正文阅读"),
        HentaiParkSourceEntry(key: "storiesonline", name: "StoriesOnline", version: "0.0.9", type: "novel", category: "novel", file: "storiesonline.js", description: "英文长短篇与连载小说，支持推荐、搜索与章节目录；部分正文需要登录"),
        HentaiParkSourceEntry(key: "catalog-dlsite", name: "DLsite", version: "0.0.8", type: "comic", category: "doujin", file: "catalog-dlsite.js", description: "排行榜与作品资料"),
        HentaiParkSourceEntry(key: "catalog-toranoana", name: "虎之穴", version: "0.0.6", type: "comic", category: "doujin", file: "catalog-toranoana.js", description: "排行榜与作品资料"),
        HentaiParkSourceEntry(key: "catalog-fanza", name: "FANZA", version: "0.0.12", type: "video", category: "jav", file: "catalog-fanza.js", description: "排行榜与作品资料"),
        HentaiParkSourceEntry(key: "catalog-mgs", name: "MGStage", version: "0.0.8", type: "video", category: "jav", file: "catalog-mgs.js", description: "排行榜与作品资料"),
        HentaiParkSourceEntry(key: "catalog-fc2", name: "FC2", version: "0.0.12", type: "video", category: "jav", file: "catalog-fc2.js", description: "排行榜与作品资料"),
        HentaiParkSourceEntry(key: "catalog-studios", name: "无码厂商", version: "0.0.12", type: "video", category: "jav", file: "catalog-studios.js", description: "排行榜与作品资料"),
        HentaiParkSourceEntry(key: "catalog-javmenu", name: "JavMenu", version: "0.0.5", type: "video", category: "jav", file: "catalog-javmenu.js", description: "排行榜与作品资料"),
        HentaiParkSourceEntry(key: "metadata-javbus", name: "JavBus", version: "0.0.4", type: "video", category: "jav", file: "metadata-javbus.js", description: "作品资料与磁链"),
        HentaiParkSourceEntry(key: "metadata-javdb", name: "JavDB", version: "0.0.3", type: "video", category: "jav", file: "metadata-javdb.js", description: "作品资料与磁链")
    ]
}
