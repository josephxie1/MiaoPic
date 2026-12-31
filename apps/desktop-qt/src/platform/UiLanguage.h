#pragma once

#include <QList>
#include <QString>
#include <QStringList>
#include <QTranslator>

namespace miaopic {

struct UiLanguageInfo {
    QString code;        ///< 语言代码，与译文文件名一致：zh_CN / en / ja / pt_BR …
    QString nativeName;  ///< 这门语言用自己的文字写出的名称：简体中文 / English / 日本語 …
};

/// 界面语言：枚举本构建带了哪些语言、把设置值解析成实际生效的语言、安装对应的翻译器。
///
/// 源码里的文案就是简体中文（`qsTr("…")` / `tr("…")` 的参数），所以简体中文不需要译文文件；
/// 其它语言各有一份 `i18n/MiaoPic_<代码>.ts`，由 lrelease 编译成 `.qm` 后嵌入程序资源
/// （`:/i18n/MiaoPic_<代码>.qm`）。
///
/// **新增一门语言不需要改这里，也不需要改 QML**：可用语言是在运行时从嵌入的资源里枚举出来的，
/// 语言名取自该译文自己对「简体中文」这一条的翻译。步骤见 apps/desktop-qt/CMakeLists.txt 里
/// `MIAOPIC_UI_LANGUAGES` 处的说明。
class UiLanguage {
public:
    /// 设置项取值「跟随系统」。
    static constexpr const char* kSystem = "system";
    /// 源语言：源码里文案所用的语言。
    static constexpr const char* kSource = "zh_CN";
    /// 国际通用语言：「跟随系统」而系统首选语言里没有任何一门可用时使用。
    static constexpr const char* kInternational = "en";

    /// 本构建可用的全部语言：源语言排第一，其余按语言代码排序。
    /// 某门语言的译文没有填写语言名时 nativeName 为空（`--health-check` 会把它当成构建缺陷拦下）。
    [[nodiscard]] static const QList<UiLanguageInfo>& available();
    [[nodiscard]] static bool isAvailable(const QString& code);

    /// 把任意设置值规整成合法值：`system` 或某个可用语言的代码；其余（如已下线的语言）一律视为 `system`。
    [[nodiscard]] static QString normalizeSetting(const QString& setting);

    /// 设置值 → 实际生效的语言代码。`system` 时按操作系统的首选语言列表匹配。
    [[nodiscard]] static QString resolve(const QString& setting);

    /// 在 `availableCodes` 里为系统首选语言列表（按优先级排序的 BCP 47 标签，如 zh-Hant-TW、en-US）挑一门：
    /// 依次看每个首选语言，语言相同才算候选，候选里优先文字相同（简体 / 繁体、拉丁 / 西里尔），再优先地区相同。
    /// 一个首选语言都匹配不上时返回 kInternational。纯函数，便于测试。
    [[nodiscard]] static QString matchSystemLanguages(const QStringList& systemLanguages,
                                                     const QStringList& availableCodes);

    /// 某个语言的译文资源路径；源语言没有译文文件，返回空串。
    [[nodiscard]] static QString translationResource(const QString& code);

    /// 切到 `code`（必须是可用语言）。
    /// 嵌入的译文资源加载不了说明构建产物本身有缺陷，直接终止进程，不退回源语言硬撑。
    void apply(const QString& code);

    [[nodiscard]] QString current() const { return m_current; }

private:
    QTranslator m_translator;
    QString m_current = QString::fromLatin1(kSource);
    bool m_installed = false;
};

}  // namespace miaopic
