// UiLanguageTest — 「跟随系统」时的语言匹配规则，以及设置值的规整。
// 匹配函数是纯函数，这里直接喂系统首选语言列表和可用语言列表，不依赖嵌入的译文资源。
#include <QtTest>

#include "platform/UiLanguage.h"

using miaopic::UiLanguage;

class UiLanguageTest : public QObject {
    Q_OBJECT

private slots:
    void matchSystemLanguages_data() {
        QTest::addColumn<QStringList>("system");
        QTest::addColumn<QStringList>("available");
        QTest::addColumn<QString>("expected");

        const QStringList two{"zh_CN", "en"};
        QTest::newRow("简体中文系统") << QStringList{"zh-Hans-CN", "en-US"} << two << "zh_CN";
        QTest::newRow("英语系统") << QStringList{"en-US"} << two << "en";
        QTest::newRow("英式英语也用英语") << QStringList{"en-GB"} << two << "en";
        QTest::newRow("新加坡简体") << QStringList{"zh-Hans-SG"} << two << "zh_CN";
        // 还没有繁体译文时，繁体用户看简体中文，比英语更接近
        QTest::newRow("繁体暂用简体") << QStringList{"zh-Hant-TW", "en-US"} << two << "zh_CN";
        // 首选语言没有译文：顺着用户自己排的优先级往下找
        QTest::newRow("日语系统第二语言是中文") << QStringList{"ja-JP", "zh-Hans-CN"} << two << "zh_CN";
        QTest::newRow("日语系统第二语言是英语") << QStringList{"ja-JP", "en-US"} << two << "en";
        // 一个都匹配不上：国际通用语言
        QTest::newRow("只有德语") << QStringList{"de-DE"} << two << "en";
        QTest::newRow("系统语言列表为空") << QStringList{} << two << "en";
        QTest::newRow("解析不了的标签被跳过") << QStringList{"??", "zh-CN"} << two << "zh_CN";

        // 以后加了语言，不改代码就应当自动生效
        const QStringList more{"zh_CN", "de", "en", "ja", "pt_BR", "pt_PT", "zh_TW"};
        QTest::newRow("加了日语后日语系统用日语") << QStringList{"ja-JP", "en-US"} << more << "ja";
        QTest::newRow("加了繁体后繁体系统用繁体") << QStringList{"zh-Hant-TW"} << more << "zh_TW";
        QTest::newRow("香港繁体按文字匹配到繁体") << QStringList{"zh-Hant-HK"} << more << "zh_TW";
        QTest::newRow("简体仍然用简体") << QStringList{"zh-Hans-CN"} << more << "zh_CN";
        QTest::newRow("巴西葡语按地区区分") << QStringList{"pt-BR"} << more << "pt_BR";
        QTest::newRow("葡萄牙葡语按地区区分") << QStringList{"pt-PT"} << more << "pt_PT";
        QTest::newRow("瑞士德语用德语") << QStringList{"de-CH", "fr-CH"} << more << "de";
        QTest::newRow("法语没有译文落到英语") << QStringList{"fr-FR"} << more << "en";
    }

    void matchSystemLanguages() {
        QFETCH(QStringList, system);
        QFETCH(QStringList, available);
        QFETCH(QString, expected);
        QCOMPARE(UiLanguage::matchSystemLanguages(system, available), expected);
    }

    void sourceLanguageIsAlwaysAvailable() {
        // 源语言不需要译文文件，任何构建里都排在可用语言的第一位，并且带着自己的语言名
        const auto& languages = UiLanguage::available();
        QVERIFY(!languages.isEmpty());
        QCOMPARE(languages.first().code, QString::fromLatin1(UiLanguage::kSource));
        QCOMPARE(languages.first().nativeName, QStringLiteral("简体中文"));
        QVERIFY(UiLanguage::isAvailable(QStringLiteral("zh_CN")));
        QVERIFY(UiLanguage::translationResource(QStringLiteral("zh_CN")).isEmpty());
    }

    void normalizeSetting() {
        QCOMPARE(UiLanguage::normalizeSetting(QStringLiteral("system")), QStringLiteral("system"));
        QCOMPARE(UiLanguage::normalizeSetting(QStringLiteral("zh_CN")), QStringLiteral("zh_CN"));
        // 配置文件里留着已下线或写错的语言代码：规整为跟随系统
        QCOMPARE(UiLanguage::normalizeSetting(QStringLiteral("tlh")), QStringLiteral("system"));
        QCOMPARE(UiLanguage::normalizeSetting(QString()), QStringLiteral("system"));
    }

    void explicitChoiceWinsOverSystem() {
        // 用户明确选了某门可用语言时，不看系统语言
        QCOMPARE(UiLanguage::resolve(QStringLiteral("zh_CN")), QStringLiteral("zh_CN"));
    }

    void translationResourcePath() {
        QCOMPARE(UiLanguage::translationResource(QStringLiteral("en")),
                 QStringLiteral(":/i18n/MiaoPic_en.qm"));
        QCOMPARE(UiLanguage::translationResource(QStringLiteral("pt_BR")),
                 QStringLiteral(":/i18n/MiaoPic_pt_BR.qm"));
    }
};

QTEST_GUILESS_MAIN(UiLanguageTest)
#include "UiLanguageTest.moc"
