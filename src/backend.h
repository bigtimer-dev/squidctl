#pragma once

#include <QNetworkAccessManager>
#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QVariantList>

struct SquidConfig {
    QString model = "inkblot";
    bool uncensor = true;
    QString prior = "auto";

    int ctx = 131072;
    int maxOut = 65536;
    bool basin = true;
    QString kv = "wht_q4";
    QString localKv = "wht_q4";
    bool n2Auto = true;
    int n2Value = 96;

    bool fast = true;
    int mtp = 7;
    int demote = 300;
    int port = 8080;

    // Advanced engine env vars from USAGE_AND_RECOMMENDATIONS.txt
    int basinResident = 2048;
    int basinCap = 8;
    double basinAlpha = 0.25;
    bool basinCofetch = true;
    int dsparkRing = 16384;
    QString draftVocab = "auto";
    bool prefixStore = true;
    int prefixCacheRamMb = 4096;
    int prefixCacheDiskMb = 16384;
    bool vision = true;
    int imageMaxTokens = 1600;
    int httpRecvTimeoutS = 10;
    int httpSendTimeoutS = 30;

    bool operator==(const SquidConfig &o) const;
    bool operator!=(const SquidConfig &o) const { return !(*this == o); }
};

class Backend : public QObject {
    Q_OBJECT

    Q_PROPERTY(QVariantList presets READ presets CONSTANT)
    Q_PROPERTY(QString activePreset READ activePreset NOTIFY configChanged)

    Q_PROPERTY(QVariantList models READ models NOTIFY modelsChanged)
    Q_PROPERTY(QVariantList priors READ priors NOTIFY modelsChanged)
    Q_PROPERTY(QString model READ model WRITE setModel NOTIFY configChanged)
    Q_PROPERTY(bool uncensor READ uncensor WRITE setUncensor NOTIFY configChanged)
    Q_PROPERTY(bool currentModelHasUncensor READ currentModelHasUncensor NOTIFY configChanged)
    Q_PROPERTY(QString prior READ prior WRITE setPrior NOTIFY configChanged)

    Q_PROPERTY(int ctx READ ctx WRITE setCtx NOTIFY configChanged)
    Q_PROPERTY(int maxOut READ maxOut WRITE setMaxOut NOTIFY configChanged)
    Q_PROPERTY(bool basin READ basin WRITE setBasin NOTIFY configChanged)
    Q_PROPERTY(QString kv READ kv WRITE setKv NOTIFY configChanged)
    Q_PROPERTY(QString localKv READ localKv WRITE setLocalKv NOTIFY configChanged)
    Q_PROPERTY(bool n2Auto READ n2Auto WRITE setN2Auto NOTIFY configChanged)
    Q_PROPERTY(int n2Value READ n2Value WRITE setN2Value NOTIFY configChanged)
    Q_PROPERTY(int effectiveN2 READ effectiveN2 NOTIFY configChanged)

    Q_PROPERTY(bool fast READ fast WRITE setFast NOTIFY configChanged)
    Q_PROPERTY(int mtp READ mtp WRITE setMtp NOTIFY configChanged)
    Q_PROPERTY(int demote READ demote WRITE setDemote NOTIFY configChanged)
    Q_PROPERTY(int port READ port WRITE setPort NOTIFY configChanged)

    Q_PROPERTY(int basinResident READ basinResident WRITE setBasinResident NOTIFY configChanged)
    Q_PROPERTY(int basinCap READ basinCap WRITE setBasinCap NOTIFY configChanged)
    Q_PROPERTY(double basinAlpha READ basinAlpha WRITE setBasinAlpha NOTIFY configChanged)
    Q_PROPERTY(bool basinCofetch READ basinCofetch WRITE setBasinCofetch NOTIFY configChanged)
    Q_PROPERTY(int dsparkRing READ dsparkRing WRITE setDsparkRing NOTIFY configChanged)
    Q_PROPERTY(QString draftVocab READ draftVocab WRITE setDraftVocab NOTIFY configChanged)
    Q_PROPERTY(bool prefixStore READ prefixStore WRITE setPrefixStore NOTIFY configChanged)
    Q_PROPERTY(int prefixCacheRamMb READ prefixCacheRamMb WRITE setPrefixCacheRamMb NOTIFY configChanged)
    Q_PROPERTY(int prefixCacheDiskMb READ prefixCacheDiskMb WRITE setPrefixCacheDiskMb NOTIFY configChanged)
    Q_PROPERTY(bool vision READ vision WRITE setVision NOTIFY configChanged)
    Q_PROPERTY(int imageMaxTokens READ imageMaxTokens WRITE setImageMaxTokens NOTIFY configChanged)
    Q_PROPERTY(int httpRecvTimeoutS READ httpRecvTimeoutS WRITE setHttpRecvTimeoutS NOTIFY configChanged)
    Q_PROPERTY(int httpSendTimeoutS READ httpSendTimeoutS WRITE setHttpSendTimeoutS NOTIFY configChanged)

    Q_PROPERTY(bool dirty READ dirty NOTIFY configChanged)
    Q_PROPERTY(QString configPath READ configPath CONSTANT)
    Q_PROPERTY(QString commandPreview READ commandPreview NOTIFY configChanged)
    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY statusChanged)
    Q_PROPERTY(bool hasError READ hasError NOTIFY statusChanged)

    Q_PROPERTY(QString serverState READ serverState NOTIFY serverChanged)
    Q_PROPERTY(QString runningSummary READ runningSummary NOTIFY serverChanged)
    Q_PROPERTY(QString serverLog READ serverLog NOTIFY serverChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY serverChanged)

public:
    explicit Backend(const QString &configPath = {}, const QString &modelsDir = {},
                     const QString &logPath = {}, const QString &ensureScript = {},
                     bool enablePolling = true, QObject *parent = nullptr);
    ~Backend() override;

    QVariantList presets() const;
    QString activePreset() const;

    QVariantList models() const { return m_models; }
    QVariantList priors() const { return m_priors; }

    QString model() const { return m_cfg.model; }
    bool uncensor() const { return m_cfg.uncensor; }
    bool currentModelHasUncensor() const;
    QString prior() const { return m_cfg.prior; }

    int ctx() const { return m_cfg.ctx; }
    int maxOut() const { return m_cfg.maxOut; }
    bool basin() const { return m_cfg.basin; }
    QString kv() const { return m_cfg.kv; }
    QString localKv() const { return m_cfg.localKv; }
    bool n2Auto() const { return m_cfg.n2Auto; }
    int n2Value() const { return m_cfg.n2Value; }
    int effectiveN2() const;

    bool fast() const { return m_cfg.fast; }
    int mtp() const { return m_cfg.mtp; }
    int demote() const { return m_cfg.demote; }
    int port() const { return m_cfg.port; }

    int basinResident() const { return m_cfg.basinResident; }
    int basinCap() const { return m_cfg.basinCap; }
    double basinAlpha() const { return m_cfg.basinAlpha; }
    bool basinCofetch() const { return m_cfg.basinCofetch; }
    int dsparkRing() const { return m_cfg.dsparkRing; }
    QString draftVocab() const { return m_cfg.draftVocab; }
    bool prefixStore() const { return m_cfg.prefixStore; }
    int prefixCacheRamMb() const { return m_cfg.prefixCacheRamMb; }
    int prefixCacheDiskMb() const { return m_cfg.prefixCacheDiskMb; }
    bool vision() const { return m_cfg.vision; }
    int imageMaxTokens() const { return m_cfg.imageMaxTokens; }
    int httpRecvTimeoutS() const { return m_cfg.httpRecvTimeoutS; }
    int httpSendTimeoutS() const { return m_cfg.httpSendTimeoutS; }

    bool dirty() const { return m_cfg != m_saved; }
    QString configPath() const { return m_configPath; }
    QString commandPreview() const;
    QString statusMessage() const { return m_statusMessage; }
    bool hasError() const { return m_hasError; }

    QString serverState() const { return m_serverState; }
    QString runningSummary() const { return m_runningSummary; }
    QString serverLog() const { return m_serverLog; }
    bool busy() const { return m_actionRunning; }

    void setModel(const QString &v);
    void setUncensor(bool v);
    void setPrior(const QString &v);
    void setCtx(int v);
    void setMaxOut(int v);
    void setBasin(bool v);
    void setKv(const QString &v);
    void setLocalKv(const QString &v);
    void setN2Auto(bool v);
    void setN2Value(int v);
    void setFast(bool v);
    void setMtp(int v);
    void setDemote(int v);
    void setPort(int v);
    void setBasinResident(int v);
    void setBasinCap(int v);
    void setBasinAlpha(double v);
    void setBasinCofetch(bool v);
    void setDsparkRing(int v);
    void setDraftVocab(const QString &v);
    void setPrefixStore(bool v);
    void setPrefixCacheRamMb(int v);
    void setPrefixCacheDiskMb(int v);
    void setVision(bool v);
    void setImageMaxTokens(int v);
    void setHttpRecvTimeoutS(int v);
    void setHttpSendTimeoutS(int v);

    Q_INVOKABLE void applyPreset(const QString &presetId);
    Q_INVOKABLE void resetDefaults();
    Q_INVOKABLE bool save();
    Q_INVOKABLE void startServer();
    Q_INVOKABLE void stopServer();
    Q_INVOKABLE void applyAndRestart();
    Q_INVOKABLE void refreshModels();
    Q_INVOKABLE void refreshStatus();
    Q_INVOKABLE void copyCommand();

    static QString serializeEnv(const SquidConfig &cfg);
    static SquidConfig parseEnv(const QString &text);

signals:
    void configChanged();
    void modelsChanged();
    void statusChanged();
    void serverChanged();

private:
    void loadFromDisk();
    void setStatus(const QString &msg, bool error = false);
    void updateLogTail();
    void probeHealth();
    void launchEnsureProcess();
    void finishAction(bool ok, const QString &message);
    QString resolvedModelPath(const QString &id) const;

    QString m_configPath;
    QString m_modelsDir;
    QString m_repoPriorsDir;
    QString m_logPath;
    QString m_ensureScript;
    bool m_enablePolling = true;

    SquidConfig m_cfg;
    SquidConfig m_saved;
    QVariantList m_models;
    QVariantList m_priors;

    QString m_statusMessage;
    bool m_hasError = false;

    QString m_serverState = "stopped";
    QString m_runningSummary;
    QString m_serverLog;
    bool m_processAlive = false;
    bool m_httpHealthy = false;
    bool m_actionRunning = false;
    bool m_restartAfterStop = false;

    QTimer m_pollTimer;
    QTimer m_stopWaitTimer;
    int m_stopWaitTicks = 0;
    QProcess m_pgrepProc;
    QProcess m_actionProc;
    QNetworkAccessManager m_net;
};
