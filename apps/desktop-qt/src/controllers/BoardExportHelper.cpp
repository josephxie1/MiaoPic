#include "controllers/BoardExportHelper.h"

#include <QColor>
#include <QColorSpace>
#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QFont>
#include <QPainter>
#include <QPainterPath>
#include <QPen>
#include <QTransform>

#include <algorithm>
#include <cmath>
#include <limits>

#include "providers/MediaImageProvider.h"

namespace miaopic {

namespace {

QColor parseColorOr(const QString& hex, const QColor& fallback) {
    if (hex.trimmed().isEmpty()) return fallback;
    const QColor c(hex.trimmed());
    return c.isValid() ? c : fallback;
}

}  // namespace

QImage applyNodeImageEffects(const QImage& src, bool hasCrop, double cx, double cy, double cw,
                             double ch, bool flipH, bool flipV, bool grayscale, double rotationDeg,
                             bool bakeRotation) {
    if (src.isNull()) return {};
    QImage img = src;
    if (hasCrop) {
        const int rx =
            std::clamp(static_cast<int>(std::round(cx * img.width())), 0, img.width() - 1);
        const int ry =
            std::clamp(static_cast<int>(std::round(cy * img.height())), 0, img.height() - 1);
        const int rw =
            std::clamp(static_cast<int>(std::round(cw * img.width())), 1, img.width() - rx);
        const int rh =
            std::clamp(static_cast<int>(std::round(ch * img.height())), 1, img.height() - ry);
        img = img.copy(rx, ry, rw, rh);
    }
    if (flipH || flipV) {
        img = img.mirrored(flipH, flipV);
    }
    if (grayscale) {
        img = img.convertToFormat(QImage::Format_ARGB32);
        const int h = img.height();
        const int w = img.width();
        for (int y = 0; y < h; ++y) {
            auto* row = reinterpret_cast<QRgb*>(img.scanLine(y));
            for (int x = 0; x < w; ++x) {
                const QRgb px = row[x];
                const int luma = std::clamp(
                    static_cast<int>(std::lround(0.2126 * qRed(px) + 0.7152 * qGreen(px) +
                                                 0.0722 * qBlue(px))),
                    0, 255);
                row[x] = qRgba(luma, luma, luma, qAlpha(px));
            }
        }
    }
    if (bakeRotation && std::abs(rotationDeg) > 1e-3) {
        QTransform tr;
        tr.rotate(rotationDeg);
        img = img.transformed(tr, Qt::SmoothTransformation);
    }
    QImage out = img.convertToFormat(QImage::Format_ARGB32);
    out.setColorSpace(QColorSpace::SRgb);
    return out;
}

CollageNodeSnap makeCollageNodeSnap(const BoardNodeItemData& n, const QPointF& worldPos) {
    CollageNodeSnap s;
    s.nodeType = n.nodeType;
    s.wx = worldPos.x();
    s.wy = worldPos.y();
    s.width = n.width;
    s.height = n.height;
    s.rotation = n.rotation;
    s.absPath = n.assetOffline ? QString() : n.assetAbsPath;
    s.fileHash = n.assetFileHash;
    s.flipH = n.cachedFlipH;
    s.flipV = n.cachedFlipV;
    s.grayscale = n.cachedGrayscale;
    s.hasCrop = n.cachedHasCrop;
    s.cropX = n.cachedCropX;
    s.cropY = n.cachedCropY;
    s.cropW = n.cachedCropW;
    s.cropH = n.cachedCropH;
    s.title = n.cachedTitle;
    s.text = n.cachedText;
    s.fontSize = n.cachedFontSize;
    s.fontWeight = n.cachedFontWeight > 0 ? n.cachedFontWeight : (n.cachedBold ? 700 : 400);
    s.italic = n.cachedItalic;
    s.underline = n.cachedUnderline;
    s.textColor = n.cachedTextColor;
    s.bgColor = n.cachedBgColor;
    s.bgOpacity = n.cachedBgOpacity;
    s.bgRadius = n.cachedBgRadius;
    s.textAlign = n.cachedTextAlign;
    s.borderColor = n.cachedBorderColor;
    return s;
}

QRectF computeCollageWorldBounds(const std::vector<CollageNodeSnap>& snaps) {
    if (snaps.empty()) return {};
    constexpr double kDegToRad = 3.14159265358979323846 / 180.0;
    double minX = std::numeric_limits<double>::infinity();
    double minY = std::numeric_limits<double>::infinity();
    double maxX = -std::numeric_limits<double>::infinity();
    double maxY = -std::numeric_limits<double>::infinity();
    for (const CollageNodeSnap& s : snaps) {
        double halfW = s.width * 0.5;
        double halfH = s.height * 0.5;
        if (std::abs(s.rotation) > 1e-3) {
            const double rad = s.rotation * kDegToRad;
            const double c = std::abs(std::cos(rad));
            const double si = std::abs(std::sin(rad));
            halfW = (s.width * c + s.height * si) * 0.5;
            halfH = (s.width * si + s.height * c) * 0.5;
        }
        const double cx = s.wx + s.width * 0.5;
        const double cy = s.wy + s.height * 0.5;
        minX = std::min(minX, cx - halfW);
        minY = std::min(minY, cy - halfH);
        maxX = std::max(maxX, cx + halfW);
        maxY = std::max(maxY, cy + halfH);
    }
    return QRectF(QPointF(minX, minY), QPointF(maxX, maxY));
}

void prerenderCollageTextLayersOnGui(std::vector<CollageNodeSnap>& snaps, double reqScale,
                                     const QString& baseFontFamily) {
    if (snaps.empty()) return;
    const QRectF bounds = computeCollageWorldBounds(snaps);
    constexpr double kMargin = 24.0;
    const double worldW = std::max(1.0, bounds.width() + kMargin * 2.0);
    const double worldH = std::max(1.0, bounds.height() + kMargin * 2.0);
    const double maxEdgeScale = 8192.0 / std::max(worldW, worldH);
    const double effScale = std::min(reqScale, maxEdgeScale);

    for (CollageNodeSnap& n : snaps) {
        if (n.nodeType == QStringLiteral("frame")) {
            const double hdrW = std::max(1.0, n.width);
            const double hdrH = std::max(1.0, std::min(28.0, n.height));
            const int tw = std::max(1, static_cast<int>(std::ceil(hdrW * effScale)));
            const int th = std::max(1, static_cast<int>(std::ceil(hdrH * effScale)));
            QImage layer(tw, th, QImage::Format_ARGB32_Premultiplied);
            layer.fill(Qt::transparent);
            QPainter tp(&layer);
            tp.setRenderHints(QPainter::Antialiasing | QPainter::TextAntialiasing);
            tp.scale(effScale, effScale);
            tp.setPen(QColor(0xF0, 0xF0, 0xF4));
            QFont hf(baseFontFamily, 10, QFont::DemiBold);
            hf.setPixelSize(13);
            tp.setFont(hf);
            //: 白板里 Frame 分组容器的默认标题
            tp.drawText(QRectF(10.0, 0.0, std::max(0.0, hdrW - 20.0), hdrH),
                        Qt::AlignVCenter | Qt::AlignLeft,
                        n.title.isEmpty() ? QCoreApplication::translate("MiaoPic", "小画板")
                                          : n.title);
            tp.end();
            n.prerenderedText = std::move(layer);
        } else if (n.nodeType == QStringLiteral("text") && !n.text.isEmpty()) {
            const double w = std::max(1.0, n.width);
            const double h = std::max(1.0, n.height);
            const int tw = std::max(1, static_cast<int>(std::ceil(w * effScale)));
            const int th = std::max(1, static_cast<int>(std::ceil(h * effScale)));
            QImage layer(tw, th, QImage::Format_ARGB32_Premultiplied);
            layer.fill(Qt::transparent);
            QPainter tp(&layer);
            tp.setRenderHints(QPainter::Antialiasing | QPainter::TextAntialiasing);
            tp.scale(effScale, effScale);
            QFont tf(baseFontFamily, 11,
                     static_cast<QFont::Weight>(std::clamp(n.fontWeight, 100, 900)), n.italic);
            tf.setPixelSize(std::clamp(static_cast<int>(std::round(n.fontSize)), 8, 200));
            tf.setUnderline(n.underline);
            tp.setFont(tf);
            tp.setPen(parseColorOr(n.textColor, QColor(0xEC, 0xEC, 0xF0)));
            int flags = Qt::TextWordWrap | Qt::AlignTop;
            if (n.textAlign == QStringLiteral("center")) flags |= Qt::AlignHCenter;
            else if (n.textAlign == QStringLiteral("right")) flags |= Qt::AlignRight;
            else flags |= Qt::AlignLeft;
            tp.drawText(QRectF(10.0, 10.0, std::max(0.0, w - 20.0), std::max(0.0, h - 20.0)), flags,
                        n.text);
            tp.end();
            n.prerenderedText = std::move(layer);
        }
    }
}

CollageExportResult renderAndSaveCollagePng(const std::vector<CollageNodeSnap>& snaps,
                                            double reqScale, const QString& localPath,
                                            const QString& cacheRoot) {
    if (snaps.empty() || localPath.isEmpty()) return {};
    const QRectF bounds = computeCollageWorldBounds(snaps);
    constexpr double kMargin = 24.0;
    const double worldW = std::max(1.0, bounds.width() + kMargin * 2.0);
    const double worldH = std::max(1.0, bounds.height() + kMargin * 2.0);
    const double maxEdgeScale = 8192.0 / std::max(worldW, worldH);
    const double effScale = std::min(reqScale, maxEdgeScale);
    const int pxW = std::max(1, static_cast<int>(std::ceil(worldW * effScale)));
    const int pxH = std::max(1, static_cast<int>(std::ceil(worldH * effScale)));

    QImage canvas(pxW, pxH, QImage::Format_ARGB32_Premultiplied);
    canvas.fill(QColor(0x12, 0x12, 0x12));

    QPainter p(&canvas);
    p.setRenderHints(QPainter::Antialiasing | QPainter::SmoothPixmapTransform);
    p.scale(effScale, effScale);
    p.translate(kMargin - bounds.left(), kMargin - bounds.top());

    for (const CollageNodeSnap& n : snaps) {
        p.save();
        const double cx = n.wx + n.width * 0.5;
        const double cy = n.wy + n.height * 0.5;
        if (std::abs(n.rotation) > 1e-3) {
            p.translate(cx, cy);
            p.rotate(n.rotation);
            p.translate(-cx, -cy);
        }
        const QRectF rect(n.wx, n.wy, n.width, n.height);

        if (n.nodeType == QStringLiteral("frame")) {
            QColor fill = parseColorOr(n.bgColor, QColor(0x18, 0x18, 0x1C));
            fill.setAlphaF(0.76f);
            const QColor border = parseColorOr(n.borderColor, QColor(0x3A, 0x3A, 0x42));
            QPainterPath path;
            path.addRoundedRect(rect, 10.0, 10.0);
            p.fillPath(path, fill);
            p.setPen(QPen(border, 1.5));
            p.drawPath(path);

            const QRectF headerRect(n.wx, n.wy, n.width, std::min(28.0, n.height));
            p.setClipPath(path);
            p.fillRect(headerRect, QColor(0x22, 0x22, 0x28, 220));
            if (!n.prerenderedText.isNull()) {
                p.drawImage(headerRect, n.prerenderedText);
            }
        } else if (n.nodeType == QStringLiteral("image")) {
            if (!n.absPath.isEmpty()) {
                MediaLoadState st;
                QImage decoded =
                    decodeRustPreviewToImage(n.absPath, cacheRoot, 2560, &st, n.fileHash);
                if (!decoded.isNull()) {
                    QImage ready =
                        applyNodeImageEffects(decoded, n.hasCrop, n.cropX, n.cropY, n.cropW,
                                              n.cropH, n.flipH, n.flipV, n.grayscale, 0.0, false);
                    const QSizeF fit =
                        QSizeF(ready.size()).scaled(rect.size(), Qt::KeepAspectRatio);
                    const QRectF dst(rect.x() + (rect.width() - fit.width()) * 0.5,
                                     rect.y() + (rect.height() - fit.height()) * 0.5, fit.width(),
                                     fit.height());
                    p.drawImage(dst, ready);
                }
            }
        } else if (n.nodeType == QStringLiteral("text")) {
            if (n.bgOpacity > 0.01) {
                QColor bg = parseColorOr(n.bgColor, QColor(0x2A, 0x2A, 0x2A));
                bg.setAlphaF(static_cast<float>(std::clamp(n.bgOpacity, 0.0, 1.0)));
                QPainterPath path;
                path.addRoundedRect(rect, n.bgRadius, n.bgRadius);
                p.fillPath(path, bg);
                p.setPen(QPen(QColor(0x42, 0x42, 0x4A, 180), 1.0));
                p.drawPath(path);
            }
            if (!n.prerenderedText.isNull()) {
                p.drawImage(rect, n.prerenderedText);
            }
        }
        p.restore();
    }
    p.end();

    QDir().mkpath(QFileInfo(localPath).absolutePath());
    return {canvas.save(localPath, "PNG"), pxW, pxH};
}

}  // namespace miaopic
