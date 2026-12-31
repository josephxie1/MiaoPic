#include "platform/UiLanguage.h"

#include <QCoreApplication>
#include <QDir>
#include <QLocale>

namespace miaopic {

namespace {

constexpr const char* kNameContext = "UiLanguage";
//: 这门语言用它自己的文字写出的名称，显示在「界面语言」的选择列表里，供说这门语言的人认出自己的那一项。英语译文填 English，日语填 日本語，依此类推。
constexpr const char* kSourceNativeName = QT_TRANSLATE_NOOP("UiLanguage", "简体中文");

constexpr QLatin1StringView kResourceDir(":/i18n");
constexpr QLatin1StringView kFilePrefix("MiaoPic_");
constexpr QLatin1StringView kFileSuffix(".qm");

}  // namespace

const QList<UiLanguageInfo>& UiLanguage::available() {
    static const QList<UiLanguageInfo> languages = [] {
        QList<UiLanguageInfo> list;
        list.append({QString::fromLatin1(kSource), QString::fromUtf8(kSourceNativeName)});

        const QDir dir(kResourceDir);
        const QStringList files =
            dir.entryList({kFilePrefix + QLatin1StringView("*") + kFileSuffix}, QDir::Files, QDir::Name);
        for (const QString& file : files) {
            const QString code =
                file.mid(kFilePrefix.size(), file.size() - kFilePrefix.size() - kFileSuffix.size());
            if (code == QLatin1String(kSource)) continue;
            // 语言名由译文自己提供：读出它对「简体中文」这一条的翻译。
            QTranslator probe;
            QString nativeName;
            if (probe.load(dir.filePath(file))) {
                nativeName = probe.translate(kNameContext, kSourceNativeName);
            }
            list.append({code, nativeName});
        }
        return list;
    }();
    return languages;
}

bool UiLanguage::isAvailable(const QString& code) {
    for (const UiLanguageInfo& info : available()) {
        if (info.code == code) return true;
    }
    return false;
}

QString UiLanguage::normalizeSetting(const QString& setting) {
    return isAvailable(setting) ? setting : QString::fromLatin1(kSystem);
}

QString UiLanguage::resolve(const QString& setting) {
    if (isAvailable(setting)) return setting;
    QStringList codes;
    for (const UiLanguageInfo& info : available()) codes.append(info.code);
    // 取系统的首选界面语言列表（而非区域格式），它是按用户偏好排好序的。
    return matchSystemLanguages(QLocale::system().uiLanguages(), codes);
}

QString UiLanguage::matchSystemLanguages(const QStringList& systemLanguages,
                                         const QStringList& availableCodes) {
    for (const QString& tag : systemLanguages) {
        const QLocale wanted(tag);
        if (wanted.language() == QLocale::C) continue;  // 解析不了的标签
        QString best;
        int bestScore = 0;
        for (const QString& code : availableCodes) {
            const QLocale have(code);
            if (have.language() != wanted.language()) continue;
            int score = 1;
            if (have.script() == wanted.script()) score += 2;
            if (have.territory() == wanted.territory()) score += 1;
            if (score > bestScore) {
                best = code;
                bestScore = score;
            }
        }
        if (!best.isEmpty()) return best;
    }
    return QString::fromLatin1(kInternational);
}

QString UiLanguage::translationResource(const QString& code) {
    if (code == QLatin1String(kSource)) return {};
    return kResourceDir + QLatin1Char('/') + kFilePrefix + code + kFileSuffix;
}

void UiLanguage::apply(const QString& code) {
    if (m_installed) {
        QCoreApplication::removeTranslator(&m_translator);
        m_installed = false;
    }
    const QString resource = translationResource(code);
    if (!resource.isEmpty()) {
        if (!m_translator.load(resource)) {
            qFatal("UI translation resource %s is missing from this build", qUtf8Printable(resource));
        }
        QCoreApplication::installTranslator(&m_translator);
        m_installed = true;
    }
    m_current = code;
}

}  // namespace miaopic
