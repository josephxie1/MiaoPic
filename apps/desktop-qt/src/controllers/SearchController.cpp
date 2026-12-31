#include "controllers/SearchController.h"

#include <QCoreApplication>

#include "controllers/AppShellController.h"
#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "miaopic_ffi.h"

namespace miaopic {

SearchController::SearchController(QObject* parent)
    : QObject(parent), m_colorPresets(buildColorPresets()) {}

void SearchController::initialize(EngineController* engineCtrl, LibraryController* libraryCtrl,
                                  AppShellController* shellCtrl) {
    m_engineCtrl = engineCtrl;
    m_libraryCtrl = libraryCtrl;
    m_shellCtrl = shellCtrl;
}

QVariantList SearchController::buildColorPresets() {
    struct Preset {
        const char* name;
        const char* hex;
    };
    static constexpr Preset kPresets[] = {
        {"红", "#DC2626"},   {"橙", "#F97316"},   {"琥珀", "#F59E0B"}, {"金", "#D4AF37"},
        {"暖黄", "#F8D25A"}, {"黄", "#FACC15"},   {"米黄", "#F5EBCD"}, {"棕", "#78482A"},
        {"绿", "#22A048"},   {"墨绿", "#164E3E"}, {"青", "#14B8A6"},   {"蓝", "#2350D2"},
        {"天蓝", "#38BDF8"}, {"藏蓝", "#1E3A6E"}, {"紫", "#8B5CF6"},   {"粉", "#F472B6"},
        {"白", "#F6F6F6"},   {"灰", "#808080"},   {"黑", "#121212"},
    };
    QVariantList out;
    out.reserve(static_cast<qsizetype>(std::size(kPresets)));
    for (const auto& p : kPresets) {
        out.append(QVariantMap{
            {QStringLiteral("name"), QString::fromUtf8(p.name)},
            {QStringLiteral("hex"), QString::fromLatin1(p.hex)},
        });
    }
    return out;
}

QVariantMap SearchController::parseQuery(const QString& queryText) const {
    const FfiCallResult res = FfiCallResult::takeRaw(miaopic_search_parse(queryText.toUtf8().constData()));
    if (!res.isOk()) {
        return {
            {QStringLiteral("scope"), QStringLiteral("current")},
            {QStringLiteral("scopeRaw"), QString()},
            {QStringLiteral("scopeLabel"), tr("当前文件夹及子文件夹")},
            {QStringLiteral("terms"), QVariantList{}},
            {QStringLiteral("hasOnlyErrors"), false},
        };
    }
    return JsonUtil::parseObject(res.payloadJsonUtf8).toVariantMap();
}

QVariantList SearchController::suggestHints(const QString& pendingToken) const {
    const QString trimmed = pendingToken.trimmed();
    const QString upper = trimmed.toUpper();
    QVariantList out;

    auto push = [&out](const QString& insertText, const QString& badge, const QString& desc,
                       const QString& colorHex = QString()) {
        out.append(QVariantMap{
            {QStringLiteral("insertText"), insertText},
            {QStringLiteral("badge"), badge},
            {QStringLiteral("desc"), desc},
            {QStringLiteral("colorHex"), colorHex},
        });
    };

    // 1) 色彩指令 C= / C! 实时联想预设色卡
    if (upper.startsWith(QStringLiteral("C=")) || upper.startsWith(QStringLiteral("C!"))) {
        const QString op = trimmed.mid(1, 1);
        const QString suffix = trimmed.mid(2).toLower();
        for (const QVariant& v : m_colorPresets) {
            const QVariantMap m = v.toMap();
            const QString cname = m.value(QStringLiteral("name")).toString();
            const QString hex = m.value(QStringLiteral("hex")).toString();
            if (suffix.isEmpty() || cname.toLower().contains(suffix) ||
                hex.toLower().contains(suffix)) {
                push(QStringLiteral("C%1%2").arg(op, cname), tr("色彩"),
                     //: %1 是「接近」或「排除」，%2 是色名，%3 是十六进制色值
                     tr("主色调 %1 %2 (%3)").arg(op == QStringLiteral("!") ? tr("排除") : tr("接近"), cname, hex),
                     hex);
                if (out.size() >= 8) break;
            }
        }
        return out;
    }

    // 2) 格式指令 F= / F!
    if (upper.startsWith(QStringLiteral("F=")) || upper.startsWith(QStringLiteral("F!"))) {
        const QString op = trimmed.mid(1, 1);
        const QString suffix = upper.mid(2);
        static const QStringList kFormats = {
            QStringLiteral("PNG"),    QStringLiteral("JPG"),    QStringLiteral("PSD"),
            QStringLiteral("PSB"),    QStringLiteral("WEBP"),   QStringLiteral("SVG"),
            QStringLiteral("GIF"),    QStringLiteral("PDF"),    QStringLiteral("AVIF"),
            QStringLiteral("JXL"),    QStringLiteral("HEIF"),   QStringLiteral("HEIC"),
            QStringLiteral("EXR"),    QStringLiteral("HDR"),    QStringLiteral("DNG"),
            QStringLiteral("CR2"),    QStringLiteral("ARW"),    QStringLiteral("NEF"),
            QStringLiteral("TGA"),    QStringLiteral("DDS"),    QStringLiteral("AI"),
            QStringLiteral("EPS"),    QStringLiteral("TIFF"),   QStringLiteral("ICO"),
            QStringLiteral("QOI"),    QStringLiteral("SKETCH"), QStringLiteral("FIG"),
            QStringLiteral("BLEND"),  QStringLiteral("KRA"),    QStringLiteral("ORA"),
            QStringLiteral("PNG,JPG"),
        };
        for (const QString& fmt : kFormats) {
            if (suffix.isEmpty() || fmt.startsWith(suffix)) {
                push(QStringLiteral("F%1%2").arg(op, fmt), tr("格式"),
                     //: %1 是运算符 = 或 !，%2 是文件格式（如 PNG）
                     tr("文件后缀 %1 %2").arg(op, fmt));
            }
        }
        return out;
    }

    // 3) 标签指令 T= / T!：自动补全当前素材库已有标签
    if (upper.startsWith(QStringLiteral("T=")) || upper.startsWith(QStringLiteral("T!"))) {
        const QString op = trimmed.mid(1, 1);
        const QString suffix = trimmed.mid(2).toLower();
        if (m_libraryCtrl != nullptr) {
            for (const QVariant& v : m_libraryCtrl->tags()) {
                const QVariantMap m = v.toMap();
                const QString tname = m.value(QStringLiteral("name")).toString();
                if (suffix.isEmpty() || tname.toLower().contains(suffix)) {
                    push(QStringLiteral("T%1%2").arg(op, tname), tr("标签"),
                         tr("命中 %n 项素材", nullptr, m.value(QStringLiteral("assetCount")).toInt()));
                    if (out.size() >= 8) break;
                }
            }
        }
        return out;
    }

    // 4) 通用指令与作用域快速提示
    struct HintDef {
        const char* insertText;
        const char* badge;
        const char* desc;
        const char* colorHex;
    };
    static constexpr HintDef kDefaults[] = {
        {"?", QT_TRANSLATE_NOOP("MiaoPic", "视觉搜图"),
         QT_TRANSLATE_NOOP("MiaoPic", "用中/英文描述画面搜图（如 ?雨夜霓虹街头，按回车搜索）"), ""},
        //: 搜索联想提示的类别徽标：搜索范围（作用域）
        {"A/", QT_TRANSLATE_NOOP("MiaoPic", "域"),
         QT_TRANSLATE_NOOP("MiaoPic", "搜索整个素材库"), ""},
        //: 搜索联想提示的类别徽标：搜索范围（作用域）
        {"./", QT_TRANSLATE_NOOP("MiaoPic", "域"),
         QT_TRANSLATE_NOOP("MiaoPic", "仅搜索当前文件夹（不含子文件夹）"), ""},
        //: 搜索联想提示的类别徽标：图片宽度
        {"W+2000", QT_TRANSLATE_NOOP("MiaoPic", "宽"),
         QT_TRANSLATE_NOOP("MiaoPic", "宽度大于 2000px（可用 W= / W- / 区间）"), ""},
        //: 搜索联想提示的类别徽标：图片高度
        {"H+1080", QT_TRANSLATE_NOOP("MiaoPic", "高"),
         QT_TRANSLATE_NOOP("MiaoPic", "高度大于 1080px"), ""},
        //: 搜索联想提示的类别徽标：宽高比
        {"R=16:9", QT_TRANSLATE_NOOP("MiaoPic", "比例"),
         QT_TRANSLATE_NOOP("MiaoPic", "宽高比 16:9（如 1:1 / R+1.5 横图）"), ""},
        //: 搜索联想提示的类别徽标：文件大小
        {"S+5M", QT_TRANSLATE_NOOP("MiaoPic", "体积"),
         QT_TRANSLATE_NOOP("MiaoPic", "文件大于 5MB（支持 K/M/G）"), ""},
        {"F=PNG", QT_TRANSLATE_NOOP("MiaoPic", "格式"),
         QT_TRANSLATE_NOOP("MiaoPic", "按格式筛选（逗号分隔，如 F=PNG,PSD）"), ""},
        {"T=", QT_TRANSLATE_NOOP("MiaoPic", "标签"),
         QT_TRANSLATE_NOOP("MiaoPic", "按标签筛选（输入自动联想）"), ""},
        //: 搜索联想提示的类别徽标：评分星级
        {"*+4", QT_TRANSLATE_NOOP("MiaoPic", "星标"),
         QT_TRANSLATE_NOOP("MiaoPic", "评分大于 4 星（如 *=5 / *=3~5）"), ""},
        {"C=暖黄", QT_TRANSLATE_NOOP("MiaoPic", "色彩"),
         QT_TRANSLATE_NOOP("MiaoPic", "按主色调筛选（色名或 #HEX）"), "#F8D25A"},
        {"D-7d", QT_TRANSLATE_NOOP("MiaoPic", "日期"),
         QT_TRANSLATE_NOOP("MiaoPic", "最近 7 天导入（如 D-30d）"), ""},
        {"MODEL=", QT_TRANSLATE_NOOP("MiaoPic", "AI 模型"),
         QT_TRANSLATE_NOOP("MiaoPic", "按 AI 生成模型筛选（如 MODEL=flux）"), ""},
        {"GEN=comfyui", QT_TRANSLATE_NOOP("MiaoPic", "AI 工具"),
         QT_TRANSLATE_NOOP("MiaoPic", "按生成工具筛选（comfyui / a1111 / novelai / midjourney）"), ""},
        {"LORA=", "LoRA",
         QT_TRANSLATE_NOOP("MiaoPic", "按 LoRA 名称筛选（如 LORA=ghibli）"), ""},
        //: 搜索联想提示的类别徽标：AI 采样步数
        {"STEPS+20", QT_TRANSLATE_NOOP("MiaoPic", "步数"),
         QT_TRANSLATE_NOOP("MiaoPic", "AI 采样步数（如 STEPS=20~35）"), ""},
        {"CFG=7", "CFG",
         QT_TRANSLATE_NOOP("MiaoPic", "AI 引导系数（如 CFG=4~8）"), ""},
        {"SAMPLER=", QT_TRANSLATE_NOOP("MiaoPic", "采样器"),
         QT_TRANSLATE_NOOP("MiaoPic", "按采样器筛选（如 SAMPLER=euler）"), ""},
        {"CAMERA=", QT_TRANSLATE_NOOP("MiaoPic", "相机"),
         QT_TRANSLATE_NOOP("MiaoPic", "按机身品牌或型号筛选（如 CAMERA=SONY）"), ""},
        {"LENS=", QT_TRANSLATE_NOOP("MiaoPic", "镜头"),
         QT_TRANSLATE_NOOP("MiaoPic", "按镜头型号筛选（如 LENS=50mm）"), ""},
        {"ISO+800", "ISO",
         QT_TRANSLATE_NOOP("MiaoPic", "按感光度筛选（如 ISO=100~800）"), ""},
        {"APERTURE-2.8", QT_TRANSLATE_NOOP("MiaoPic", "光圈"),
         QT_TRANSLATE_NOOP("MiaoPic", "按光圈筛选（如 APERTURE=1.4~4）"), ""},
        {"FOCAL=50", QT_TRANSLATE_NOOP("MiaoPic", "焦距"),
         QT_TRANSLATE_NOOP("MiaoPic", "按焦距筛选（如 FOCAL=24~70）"), ""},
        {"SHUTTER-1/500", QT_TRANSLATE_NOOP("MiaoPic", "快门"),
         QT_TRANSLATE_NOOP("MiaoPic", "按快门速度筛选（如 SHUTTER=1/1000~1/60）"), ""},
        //: 搜索联想提示的类别徽标：版权来源
        {"SRC=ai", QT_TRANSLATE_NOOP("MiaoPic", "溯源"),
         QT_TRANSLATE_NOOP("MiaoPic", "按版权来源筛选（ai / commercial / ref / unknown）"), ""},
        //: 搜索联想提示的类别徽标：图片里的文字（OCR）
        {"OCR=", QT_TRANSLATE_NOOP("MiaoPic", "图内字"),
         QT_TRANSLATE_NOOP("MiaoPic", "检索海报/UI 截图中的 OCR 文字"), ""},
    };
    const bool isVisualPrefix =
        trimmed.startsWith(QLatin1Char('?')) || trimmed.startsWith(QChar(0xFF1F));
    for (const auto& h : kDefaults) {
        const QString ins = QString::fromUtf8(h.insertText);
        const bool matchVisual = isVisualPrefix && ins == QStringLiteral("?");
        if (trimmed.isEmpty() || matchVisual || ins.toUpper().startsWith(upper)) {
            push(ins, QCoreApplication::translate("MiaoPic", h.badge),
                 QCoreApplication::translate("MiaoPic", h.desc), QString::fromLatin1(h.colorHex));
            if (out.size() >= 8) break;
        }
    }
    return out;
}

template <typename FfiFn, typename OkFn, typename... Args>
void SearchController::dispatchSmartOp(const QString& action, const QString& errPrefix, FfiFn ffiFn,
                                       OkFn&& onOk, Args&&... args) {
    const uint64_t epoch = m_libraryCtrl->libraryEpoch();
    FfiAsync::dispatchJson(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this, ffiFn,
        [this, epoch]() { return m_libraryCtrl != nullptr && m_libraryCtrl->libraryEpoch() == epoch; },
        std::forward<OkFn>(onOk),
        [this, action, errPrefix](const FfiCallResult& res) {
            emit smartFolderFailed(action, res.codeStr, res.message);
            showToast(errPrefix + res.message, QStringLiteral("error"));
        },
        m_libraryCtrl->currentDbPath().toUtf8().constData(), std::forward<Args>(args)...);
}

void SearchController::createSmartFolder(const QString& name, const QString& queryText) {
    const QString n = name.trimmed();
    const QString q = queryText.trimmed();
    if (n.isEmpty() || q.isEmpty() || !ensureWritable(QStringLiteral("createSmartFolder"))) return;
    dispatchSmartOp(
        QStringLiteral("createSmartFolder"), tr("保存智能文件夹失败："),
        miaopic_smart_folder_create_async,
        [this, n](const QJsonObject& obj) {
            const QString id = obj.value(QStringLiteral("id")).toString();
            showToast(tr("已保存智能文件夹「%1」").arg(n), QStringLiteral("ok"));
            if (m_libraryCtrl != nullptr) m_libraryCtrl->notifyDataMutated();
            emit smartFolderCreated(id, n);
        },
        n.toUtf8().constData(), q.toUtf8().constData());
}

void SearchController::renameSmartFolder(const QString& id, const QString& newName) {
    const QString nn = newName.trimmed();
    if (id.isEmpty() || nn.isEmpty() || !ensureWritable(QStringLiteral("renameSmartFolder"))) return;
    dispatchSmartOp(
        QStringLiteral("renameSmartFolder"), tr("重命名智能文件夹失败："),
        miaopic_smart_folder_rename_async,
        [this, nn](const QJsonObject&) {
            showToast(tr("已重命名为「%1」").arg(nn), QStringLiteral("ok"));
            if (m_libraryCtrl != nullptr) m_libraryCtrl->notifyDataMutated();
        },
        id.toUtf8().constData(), nn.toUtf8().constData());
}

void SearchController::deleteSmartFolder(const QString& id) {
    if (id.isEmpty() || !ensureWritable(QStringLiteral("deleteSmartFolder"))) return;
    dispatchSmartOp(
        QStringLiteral("deleteSmartFolder"), tr("删除智能文件夹失败："),
        miaopic_smart_folder_delete_async,
        [this, id](const QJsonObject&) {
            showToast(tr("已删除智能文件夹"), QStringLiteral("info"));
            if (m_libraryCtrl != nullptr) {
                if (m_libraryCtrl->activeSmartFolderId() == id) m_libraryCtrl->clearSearchQuery();
                m_libraryCtrl->notifyDataMutated();
            }
        },
        id.toUtf8().constData());
}

bool SearchController::ensureWritable(const QString& action) {
    if (m_engineCtrl == nullptr || !m_engineCtrl->engineHandle().isValid() ||
        m_libraryCtrl == nullptr || !m_libraryCtrl->libraryOpen()) {
        emit smartFolderFailed(action, QStringLiteral("ERR_INVALID_ARGS"), tr("请先打开素材库"));
        return false;
    }
    if (m_libraryCtrl->readOnly()) {
        const QString msg = tr("当前素材库处于只读模式，禁止修改智能文件夹");
        showToast(msg, QStringLiteral("error"));
        emit smartFolderFailed(action, QStringLiteral("ERR_DB_LOCKED"), msg);
        return false;
    }
    return true;
}

void SearchController::showToast(const QString& msg, const QString& tone) {
    if (m_shellCtrl != nullptr) {
        m_shellCtrl->showToast(msg, tone);
    }
}

}  // namespace miaopic
