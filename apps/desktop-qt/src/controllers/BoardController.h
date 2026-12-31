#pragma once

#include <QHash>
#include <QJsonObject>
#include <QObject>
#include <QPointF>
#include <QQmlEngine>
#include <QRectF>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <cstdint>
#include <functional>
#include <vector>

#include "controllers/ControllerCommon.h"
#include "models/BoardNodesModel.h"

namespace miaopic {

class AppShellController;
class EngineController;
class LibraryController;
class MediaRegistry;

struct BoardDirtySet {
    bool viewport = false;
    bool bg = false;
    bool nodeCount = false;
    QSet<QString> upserts;
    QSet<QString> deletes;

    [[nodiscard]] bool isEmpty() const noexcept {
        return !viewport && !bg && upserts.isEmpty() && deletes.isEmpty();
    }
    void clear() {
        viewport = bg = nodeCount = false;
        upserts.clear();
        deletes.clear();
    }
    void mergeOlder(const BoardDirtySet& older) {
        viewport = viewport || older.viewport;
        bg = bg || older.bg;
        nodeCount = nodeCount || older.nodeCount;
        for (const QString& id : older.upserts) {
            if (!deletes.contains(id)) upserts.insert(id);
        }
        for (const QString& id : older.deletes) {
            if (!upserts.contains(id)) deletes.insert(id);
        }
    }
};

/// Patch 撤销 / 重做栈单条记录（记录变更前后的节点快照与增删集合）。
struct BoardUndoEntry {
    QHash<QString, BoardNodeItemData> beforeNodes;
    QHash<QString, BoardNodeItemData> afterNodes;
    QStringList addedIds;
    QStringList deletedIds;
};

/// Step 1.6 自由白板控制器（QML 单例）：
/// 60fps 内存交互 + pointerup/300ms 脏节点单事务落库 + Rust 几何/规格化/Fractional Z-Order +
/// Patch Undo/Redo 栈 + `.mboard` ZIP 导出 + 画廊删除反向引用告警。
class BoardController : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(bool boardOpen READ boardOpen NOTIFY boardStateChanged)
    Q_PROPERTY(QString boardId READ boardId NOTIFY boardStateChanged)
    Q_PROPERTY(QString boardName READ boardName NOTIFY boardStateChanged)
    Q_PROPERTY(QString bgStyle READ bgStyle NOTIFY boardStateChanged)
    Q_PROPERTY(double viewportX READ viewportX NOTIFY viewportChanged)
    Q_PROPERTY(double viewportY READ viewportY NOTIFY viewportChanged)
    Q_PROPERTY(double viewportZoom READ viewportZoom NOTIFY viewportChanged)
    Q_PROPERTY(QVariantList nodes READ nodes NOTIFY nodesChanged)
    Q_PROPERTY(QAbstractListModel* nodesModel READ nodesModel CONSTANT)
    Q_PROPERTY(int nodeCount READ nodeCount NOTIFY nodesChanged)
    Q_PROPERTY(QStringList selectedNodeIds READ selectedNodeIds NOTIFY selectionChanged)
    Q_PROPERTY(int selectedCount READ selectedCount NOTIFY selectionChanged)
    Q_PROPERTY(bool hasSelectedTextNode READ hasSelectedTextNode NOTIFY selectionChanged)
    Q_PROPERTY(QStringList selectedTextNodeIds READ selectedTextNodeIds NOTIFY selectionChanged)
    Q_PROPERTY(QRectF selectedTextWorldRect READ selectedTextWorldRect NOTIFY activeTextStyleChanged)
    Q_PROPERTY(QString activeTextNodeId READ activeTextNodeId NOTIFY activeTextStyleChanged)
    Q_PROPERTY(int activeTextFontSize READ activeTextFontSize NOTIFY activeTextStyleChanged)
    Q_PROPERTY(bool activeTextBold READ activeTextBold NOTIFY activeTextStyleChanged)
    Q_PROPERTY(bool activeTextItalic READ activeTextItalic NOTIFY activeTextStyleChanged)
    Q_PROPERTY(bool activeTextUnderline READ activeTextUnderline NOTIFY activeTextStyleChanged)
    Q_PROPERTY(int activeTextFontWeight READ activeTextFontWeight NOTIFY activeTextStyleChanged)
    Q_PROPERTY(QString activeTextColor READ activeTextColor NOTIFY activeTextStyleChanged)
    Q_PROPERTY(QString activeTextBgColor READ activeTextBgColor NOTIFY activeTextStyleChanged)
    Q_PROPERTY(int activeTextBgOpacityPercent READ activeTextBgOpacityPercent NOTIFY activeTextStyleChanged)
    Q_PROPERTY(int activeTextBgRadius READ activeTextBgRadius NOTIFY activeTextStyleChanged)
    Q_PROPERTY(bool hasSelectedImageDock READ hasSelectedImageDock NOTIFY activeImageStateChanged)
    Q_PROPERTY(QStringList selectedImageNodeIds READ selectedImageNodeIds NOTIFY activeImageStateChanged)
    Q_PROPERTY(int selectedImageCount READ selectedImageCount NOTIFY activeImageStateChanged)
    Q_PROPERTY(QRectF selectedImageWorldRect READ selectedImageWorldRect NOTIFY activeImageStateChanged)
    Q_PROPERTY(QString activeImageNodeId READ activeImageNodeId NOTIFY activeImageStateChanged)
    Q_PROPERTY(bool activeImageMissing READ activeImageMissing NOTIFY activeImageStateChanged)
    Q_PROPERTY(bool activeImageOffline READ activeImageOffline NOTIFY activeImageStateChanged)
    Q_PROPERTY(bool activeImageLocked READ activeImageLocked NOTIFY activeImageStateChanged)
    Q_PROPERTY(bool activeImageFlipH READ activeImageFlipH NOTIFY activeImageStateChanged)
    Q_PROPERTY(bool activeImageFlipV READ activeImageFlipV NOTIFY activeImageStateChanged)
    Q_PROPERTY(double activeImageRotation READ activeImageRotation NOTIFY activeImageStateChanged)
    Q_PROPERTY(bool activeImageGrayscale READ activeImageGrayscale NOTIFY activeImageStateChanged)
    Q_PROPERTY(bool activeImageHasCrop READ activeImageHasCrop NOTIFY activeImageStateChanged)
    Q_PROPERTY(bool activeImageHasTransform READ activeImageHasTransform NOTIFY activeImageStateChanged)
    Q_PROPERTY(bool canUndo READ canUndo NOTIFY historyChanged)
    Q_PROPERTY(bool canRedo READ canRedo NOTIFY historyChanged)
    Q_PROPERTY(QVariantList reverseRefBoards READ reverseRefBoards NOTIFY reverseRefChanged)

public:
    explicit BoardController(QObject* parent);
    ~BoardController() override;

    MIAOPIC_QML_SINGLETON(BoardController);

    void initialize(EngineController* engineCtrl, LibraryController* libraryCtrl,
                    MediaRegistry* mediaRegistry, AppShellController* shellCtrl);

    // 白板生命周期 CRUD
    Q_INVOKABLE void createBoard(const QString& name, const QString& bgStyle = QStringLiteral("dots"),
                                 bool openAfterCreate = true);
    Q_INVOKABLE void renameBoard(const QString& boardId, const QString& newName);
    Q_INVOKABLE void deleteBoard(const QString& boardId);
    Q_INVOKABLE void openBoard(const QString& boardId);
    Q_INVOKABLE void closeBoard();
    void reloadBoardFromExternalMutation(const QString& boardId);
    void onAssetsPermanentlyRemoved(const QStringList& assetIds);

    // 画布视口与背景样式（60fps 内存更新 + 300ms/松手单事务脏落库）
    Q_INVOKABLE void setViewportInMemory(double vpX, double vpY, double zoom, bool commitSoon = false);
    Q_INVOKABLE void setBgStyle(const QString& style);
    Q_INVOKABLE void cycleBgStyle();
    Q_INVOKABLE void flushDirtyPatch();
    Q_INVOKABLE void flushDirtyPatchSync();

    // 节点创建 / 编辑 / 删除 / 60fps 拖拽与缩放
    Q_INVOKABLE QString addFrameNode(const QString& title, double worldX, double worldY,
                                     double width = 560.0, double height = 400.0);
    Q_INVOKABLE void addImageNodes(const QStringList& assetIds, double worldX, double worldY);
    Q_INVOKABLE void dropImageNodesAtWorld(const QStringList& assetIds, double worldX,
                                           double worldY);
    void dropImportedAssetsAtWorld(const QString& boardId, double worldX, double worldY,
                                   const QVariantList& resolvedAssets);
    Q_INVOKABLE QVariantMap hitTestDropFrameAtWorld(double worldX, double worldY) const;
    Q_INVOKABLE QString addTextNode(const QString& text, double worldX, double worldY,
                                    double width = 240.0, double height = 110.0);
    Q_INVOKABLE void updateNodeText(const QString& nodeId, const QString& textOrTitle);
    Q_INVOKABLE QVariantMap nodeById(const QString& nodeId) const;
    Q_INVOKABLE QStringList selectedTextNodeIds() const;
    void beginStyleEdit(const QStringList& nodeIds);
    Q_INVOKABLE void previewTextStyle(const QStringList& nodeIds, const QVariantMap& stylePatch);
    Q_INVOKABLE void commitStyleEdit();
    Q_INVOKABLE void updateTextStyle(const QStringList& nodeIds, const QVariantMap& stylePatch);
    void resetTextStyle(const QStringList& nodeIds);
    Q_INVOKABLE void beginSelectedTextStyleEdit() { beginStyleEdit(selectedTextNodeIds()); }
    Q_INVOKABLE void setSelectedTextFontSize(int size) {
        applySelectedTextPatch({{QStringLiteral("fontSize"), std::clamp(size, 8, 200)}});
    }
    Q_INVOKABLE void toggleSelectedTextBold();
    Q_INVOKABLE void toggleSelectedTextItalic() {
        applySelectedTextPatch({{QStringLiteral("italic"), !activeTextItalic()}});
    }
    Q_INVOKABLE void toggleSelectedTextUnderline() {
        applySelectedTextPatch({{QStringLiteral("underline"), !activeTextUnderline()}});
    }
    Q_INVOKABLE void setSelectedTextFontWeight(int weight, bool previewOnly = false);
    Q_INVOKABLE void setSelectedTextColor(const QString& hex, bool previewOnly = false) {
        applySelectedTextPatch({{QStringLiteral("textColor"), hex}}, previewOnly);
    }
    Q_INVOKABLE void setSelectedTextBgColor(const QString& hex, bool previewOnly = false);
    Q_INVOKABLE void setSelectedTextBgOpacity(int percent, bool previewOnly = false) {
        applySelectedTextPatch(
            {{QStringLiteral("bgOpacity"), static_cast<double>(std::clamp(percent, 0, 100)) / 100.0}},
            previewOnly);
    }
    Q_INVOKABLE void setSelectedTextBgRadius(int radius, bool previewOnly = false) {
        applySelectedTextPatch(
            {{QStringLiteral("bgRadius"), static_cast<double>(std::clamp(radius, 0, 64))}},
            previewOnly);
    }
    Q_INVOKABLE void resetSelectedTextStyle() { resetTextStyle(selectedTextNodeIds()); }
    Q_INVOKABLE void deleteSelectedNodes();

    Q_INVOKABLE void beginTransform(const QStringList& nodeIds);
    Q_INVOKABLE void moveNodesInMemory(const QStringList& nodeIds, double dxWorld, double dyWorld);
    Q_INVOKABLE void setNodeRectInMemory(const QString& nodeId, double newWx, double newWy,
                                         double newW, double newH);
    Q_INVOKABLE void finishTransform(bool tryAutoReparent = true);

    // 选择集与命中测试
    Q_INVOKABLE void selectNode(const QString& nodeId, bool additive = false);
    Q_INVOKABLE void selectNodesInWorldRect(double wx, double wy, double ww, double wh,
                                            bool additive = false,
                                            const QString& excludeFrameId = QString());
    Q_INVOKABLE void selectAllNodes();
    Q_INVOKABLE void clearSelection();
    Q_INVOKABLE QString hitTestNodeAtWorld(double wx, double wy) const;
    Q_INVOKABLE void prepareContextMenuSelection(const QString& hitNodeId);
    Q_INVOKABLE QVariantMap selectionSummary() const;
    Q_INVOKABLE bool isNodeEffectivelyLocked(const QString& nodeId) const;

    // Rust 单一真源几何运算、PureRef 四种规格化、自动排列、跨小画板重挂、Fractional Z-Order、Undo/Redo
    Q_INVOKABLE void alignSelected(const QString& mode);
    Q_INVOKABLE void normalizeSelected(const QString& mode, double targetValue = 0.0);
    Q_INVOKABLE void autoArrangeSelected(const QString& mode, double gap = 14.0);
    Q_INVOKABLE void reparentNode(const QString& nodeId, const QString& newParentId);
    Q_INVOKABLE void bringSelectedToFront();
    Q_INVOKABLE void bringSelectedForward();
    Q_INVOKABLE void sendSelectedBackward();
    Q_INVOKABLE void sendSelectedToBack();
    Q_INVOKABLE void undo() { stepHistory(true); }
    Q_INVOKABLE void redo() { stepHistory(false); }

    // 非破坏性图片变换、裁剪、重置与替换
    Q_INVOKABLE void toggleImageFlipH(const QStringList& nodeIds);
    Q_INVOKABLE void toggleImageFlipV(const QStringList& nodeIds);
    Q_INVOKABLE void rotateImageCw90(const QStringList& nodeIds);
    Q_INVOKABLE void toggleImageGrayscale(const QStringList& nodeIds);
    Q_INVOKABLE void setImageCrop(const QString& nodeId, double cx, double cy, double cw, double ch);
    Q_INVOKABLE void clearImageCrop(const QString& nodeId);
    Q_INVOKABLE void resetImageSize1to1(const QString& nodeId);
    Q_INVOKABLE void resetImageTransforms(const QString& nodeId);
    Q_INVOKABLE void clearSelectedImagesCrop();
    Q_INVOKABLE void resetSelectedImagesSize1to1();
    Q_INVOKABLE void resetSelectedImagesTransforms();
    Q_INVOKABLE void replaceImageNodeAsset(const QString& nodeId, const QString& newAssetId);

    // 分组、小画板、锁定、便签形态与对齐、克隆、剪贴板与拼图导出
    //: 白板里 Frame 分组容器的默认标题
    Q_INVOKABLE QString wrapSelectedInFrame(const QString& title = tr("小画板"),
                                            double padding = 24.0);
    Q_INVOKABLE void detachSelectedFromFrame();
    Q_INVOKABLE void attachNodeToOverlappingFrame(const QString& nodeId);
    Q_INVOKABLE void ungroupFrame(const QString& frameId);
    Q_INVOKABLE void fitFrameToContent(const QString& frameId, double padding = 24.0);
    Q_INVOKABLE void deleteFrameWithChildren(const QString& frameId);
    Q_INVOKABLE void toggleLockSelected();
    Q_INVOKABLE void toggleTextVariant(const QString& nodeId);
    Q_INVOKABLE void setTextAlign(const QStringList& nodeIds, const QString& align);
    Q_INVOKABLE void setFrameColors(const QString& frameId, const QString& bgColor,
                                    const QString& borderColor);
    Q_INVOKABLE void cloneSelectedNodes();
    Q_INVOKABLE void copySelectedNodesToClipboard();
    Q_INVOKABLE void pasteAtWorld(double worldX, double worldY);
    Q_INVOKABLE bool canPaste() const;
    Q_INVOKABLE QVariantMap computeFitAllViewport(double viewWidth, double viewHeight,
                                                  double margin = 64.0) const;
    Q_INVOKABLE void exportNodesAsCollagePng(const QStringList& nodeIds,
                                             const QString& outputPathOrUrl, double scale = 2.0);

    // 导出与画廊删除前反向引用告警
    Q_INVOKABLE void exportMboard(const QString& outputPathOrUrl, bool includeOriginals = true);
    Q_INVOKABLE void checkAssetBoardReferences(const QStringList& assetIds);
    Q_INVOKABLE void clearReverseRefBoards();

    [[nodiscard]] bool boardOpen() const noexcept { return m_boardOpen; }
    [[nodiscard]] QString boardId() const { return m_boardId; }
    [[nodiscard]] QString boardName() const { return m_boardName; }
    [[nodiscard]] QString bgStyle() const { return m_bgStyle; }
    [[nodiscard]] double viewportX() const noexcept { return m_vpX; }
    [[nodiscard]] double viewportY() const noexcept { return m_vpY; }
    [[nodiscard]] double viewportZoom() const noexcept { return m_vpZoom; }
    [[nodiscard]] QVariantList nodes() const;
    [[nodiscard]] QAbstractListModel* nodesModel() noexcept { return &m_nodesModel; }
    [[nodiscard]] int nodeCount() const noexcept { return static_cast<int>(m_nodes.size()); }
    [[nodiscard]] QStringList selectedNodeIds() const { return m_selectedIds; }
    [[nodiscard]] int selectedCount() const noexcept { return static_cast<int>(m_selectedIds.size()); }
    [[nodiscard]] bool hasSelectedTextNode() const;
    [[nodiscard]] QRectF selectedTextWorldRect() const;
    [[nodiscard]] QString activeTextNodeId() const;
    [[nodiscard]] int activeTextFontSize() const;
    [[nodiscard]] bool activeTextBold() const;
    [[nodiscard]] bool activeTextItalic() const;
    [[nodiscard]] bool activeTextUnderline() const;
    [[nodiscard]] int activeTextFontWeight() const;
    [[nodiscard]] QString activeTextColor() const;
    [[nodiscard]] QString activeTextBgColor() const;
    [[nodiscard]] int activeTextBgOpacityPercent() const;
    [[nodiscard]] int activeTextBgRadius() const;
    [[nodiscard]] bool hasSelectedImageDock() const;
    [[nodiscard]] QStringList selectedImageNodeIds() const;
    [[nodiscard]] int selectedImageCount() const;
    [[nodiscard]] QRectF selectedImageWorldRect() const;
    [[nodiscard]] QString activeImageNodeId() const;
    [[nodiscard]] bool activeImageMissing() const;
    [[nodiscard]] bool activeImageOffline() const;
    [[nodiscard]] bool activeImageLocked() const;
    [[nodiscard]] bool activeImageFlipH() const;
    [[nodiscard]] bool activeImageFlipV() const;
    [[nodiscard]] double activeImageRotation() const;
    [[nodiscard]] bool activeImageGrayscale() const;
    [[nodiscard]] bool activeImageHasCrop() const;
    [[nodiscard]] bool activeImageHasTransform() const;
    [[nodiscard]] bool canUndo() const noexcept { return !m_undoStack.empty(); }
    [[nodiscard]] bool canRedo() const noexcept { return !m_redoStack.empty(); }
    [[nodiscard]] bool patchBusy() const noexcept { return m_patchInFlight || m_patchPending; }
    [[nodiscard]] QVariantList reverseRefBoards() const { return m_reverseRefBoards; }

signals:
    void boardStateChanged();
    void viewportChanged();
    void nodesChanged();
    void selectionChanged();
    void activeTextStyleChanged();
    void activeImageStateChanged();
    void historyChanged();
    void reverseRefChanged();
    void boardCreated(const QString& boardId, const QString& name);
    void boardCreateFailed(const QString& name);
    void boardLoaded(const QString& boardId);
    void patchCommitted(const QString& boardId, bool ok);
    void exportCompleted(bool ok, const QString& outputPath, const QString& message);

private:
    bool ensureWritable(const QString& action);
    [[nodiscard]] bool canEditInMemory() const;
    void showToast(const QString& msg, const QString& tone = QStringLiteral("info"));
    void rebuildNodeIndex();
    void rebuildNodesVariant();
    BoardNodeModelRow makeModelRow(const BoardNodeItemData& n) const;
    void patchNodesGeometryInPlace(const QVector<int>& rows);
    void patchNodesStyleInPlace(const QVector<int>& rows);
    void patchNodesVisualPropsInPlace(const QVector<int>& rows);
    void patchNodeTextInPlace(int row);
    void registerNodeAssets();
    QPointF computeWorldPos(const QString& nodeId) const;
    int findNodeIndex(const QString& nodeId) const;
    [[nodiscard]] QString currentMaxZ() const;
    [[nodiscard]] static QString nextFractionalZAfter(const QString& prevZ);
    QString nextLocalTopZ() const;
    struct BoardImageDropInput {
        QString assetId;
        QString fileName;
        QString ext;
        QString absPath;
        QString fileHash;
        double naturalWidth = 0.0;
        double naturalHeight = 0.0;
        bool isOffline = false;
    };
    void addImageNodesInternal(const QVector<BoardImageDropInput>& items, double worldX,
                               double worldY, bool centerOnDropPoint, bool autoAttachToFrame,
                               bool showFeedbackToast);
    QString addSimpleNode(const QString& nodeType, const QString& propKey, const QString& propVal,
                          double worldX, double worldY, double minW, double minH, double width,
                          double height);
    QJsonObject buildDirtyPatchJson(uint64_t patchSeq) const;
    void resetSessionTracking();
    void syncSelectionToModel();
    QJsonObject buildGeoNodesPayload(const QString& op, const QString& mode,
                                     const QStringList& selectedIds) const;
    QJsonObject buildGeoNodesPayload(const QString& op, const QString& mode) const {
        return buildGeoNodesPayload(op, mode, m_selectedIds);
    }
    [[nodiscard]] QStringList filterUnlockedSelected(int* outLockedCount = nullptr) const;
    bool reparentNodeInternal(const QString& nodeId, const QString& newParentId,
                              bool recordUndoAndFlush, bool notifyLocked,
                              bool deferRebuild = false);
    void copyImageNodeBitmapInternal(const QString& nodeId, bool includeBoardNodes,
                                     const QString& boardMarker);
    QJsonObject buildZOrderPayload(const QString& mode, const QStringList& selectedLayerIds,
                                   bool framesLayer) const;
    template <typename ApplyFn>
    void applyGeoOp(const QJsonObject& req, const QString& errPrefix, ApplyFn&& applyFn);
    void reorderSelectedLayer(const QString& mode);
    QString findOverlappingFrameId(const QString& nodeId) const;
    QStringList collectDescendantIds(const QString& frameId) const;
    bool mutateImageNodesProps(const QStringList& nodeIds,
                               const std::function<bool(BoardNodeItemData&, QJsonObject&)>& fn);
    void pushUndo(BoardUndoEntry entry);
    void applyUndoEntry(const BoardUndoEntry& entry, bool isUndo);
    void stepHistory(bool isUndo);
    void markDirtyUpsert(const QString& nodeId) {
        m_dirty.deletes.remove(nodeId);
        m_dirty.upserts.insert(nodeId);
    }
    void scheduleDirtyFlush() { m_dirtyFlushTimer.start(); }
    [[nodiscard]] const BoardNodeItemData* activeSelectedTextNode() const;
    [[nodiscard]] const BoardNodeItemData* activeSelectedImageNode() const;
    [[nodiscard]] QHash<QString, BoardNodeItemData> snapshotTextNodes(
        const QStringList& nodeIds) const;
    void commitStyleDiff(const QHash<QString, BoardNodeItemData>& beforeMap, bool patchInPlace);
    bool applyTextStylePatchInMemory(const QStringList& nodeIds, const QVariantMap& stylePatch);
    void applySelectedTextPatch(const QVariantMap& patch, bool previewOnly = false);
    static QString makeNodeId();

    EngineController* m_engineCtrl = nullptr;
    LibraryController* m_libraryCtrl = nullptr;
    MediaRegistry* m_mediaRegistry = nullptr;
    AppShellController* m_shellCtrl = nullptr;

    QTimer m_dirtyFlushTimer;
    bool m_boardOpen = false;
    QString m_boardId;
    QString m_boardDbPath;
    uint64_t m_boardLibraryEpoch = 0;
    QString m_boardName;
    QString m_bgStyle = QStringLiteral("dots");
    double m_vpX = 0.0;
    double m_vpY = 0.0;
    double m_vpZoom = 1.0;
    uint64_t m_loadSeq = 0;
    uint64_t m_reverseRefSeq = 0;
    uint64_t m_copySeq = 0;

    std::vector<BoardNodeItemData> m_nodes;
    QHash<QString, int> m_nodeIndexById;
    mutable QVariantList m_nodesVariant;
    mutable bool m_nodesVariantDirty = false;
    BoardNodesModel m_nodesModel;
    QStringList m_selectedIds;
    QSet<QString> m_selectedIdSet;

    // 脏节点批处理队列（严格串行化在途落库请求，并与 Rust 端单调 patchSeq 协同杜绝乱序覆盖）
    bool m_patchInFlight = false;
    bool m_patchPending = false;
    uint64_t m_patchSeq = 0;
    int m_patchRetryCount = 0;
    QString m_patchBoardId;
    BoardDirtySet m_dirty;
    BoardDirtySet m_inFlightDirty;

    // 拖拽变换 / 样式连续拖拽前快照（用于生成单次 Undo 记录）
    QHash<QString, BoardNodeItemData> m_transformBefore;
    QHash<QString, BoardNodeItemData> m_styleBefore;
    std::vector<BoardUndoEntry> m_undoStack;
    std::vector<BoardUndoEntry> m_redoStack;
    std::vector<BoardNodeItemData> m_nodeClipboard;
    QString m_lastCopiedClipboardMarker;
    QVariantList m_reverseRefBoards;
};

}  // namespace miaopic
