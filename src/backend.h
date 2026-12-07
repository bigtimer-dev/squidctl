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

    // Qwen4-35B-A3B engine options (squid-qwen4)
    QString qwen4Mode = "nvfp4";
    QString qwen4Kv = "q4";
    QString qwen4Effort = "high";
    bool qwen4Basin = false;
    int qwen4VramLayers = 0;
    bool qwen4Ple = true;
    int qwen4Mtp = 1;
    int qwen4MtpVocab = 98304;
    bool qwen4Dflash2 = true;
    QString qwen4Dflash2Mode = "nvfp4";
    int qwen4Dflash2Vocab = 98304;
    bool qwen4Lookup = true;
    int qwen4PrefixRamMb = 2048;
    QString qwen4PrefixDir;
    double qwen4Temp = 1.0;
    double qwen4TopP = 0.95;
    double qwen4MinP = 0.0;
    int qwen4TopK = 20;
    double qwen4PresencePenalty = 1.0;
    int qwen4MaxThinkTokens = 0;
    bool qwen4Loop4hc = false;
    int qwen4Loop4hcPasses = 3;
    bool qwen4Loop4hcSplit = true;
    double qwen4Loop4hcCd = 0.0;
    bool qwen4Loop4hcMtpAdapter = true;
    bool qwen4PrefillFp8 = true;
    int qwen4MoeSpecBudget = 0;

    bool operator==(const SquidConfig &o) const;
    bool operator!=(const SquidConfig &o) const { return !(*this == o); }
};

class Backend : public QObject {
    Q_OBJECT

    Q_PROPERTY(QVariantList presets READ presets NOTIFY configChanged)
    Q_PROPERTY(QString activePreset READ activePreset NOTIFY configChanged)
    Q_PROPERTY(bool isQwen4 READ isQwen4 NOTIFY configChanged)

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

    Q_PROPERTY(QString qwen4Mode READ qwen4Mode WRITE setQwen4Mode NOTIFY configChanged)
    Q_PROPERTY(QString qwen4Kv READ qwen4Kv WRITE setQwen4Kv NOTIFY configChanged)
    Q_PROPERTY(QString qwen4Effort READ qwen4Effort WRITE setQwen4Effort NOTIFY configChanged)
    Q_PROPERTY(bool qwen4Basin READ qwen4Basin WRITE setQwen4Basin NOTIFY configChanged)
    Q_PROPERTY(int qwen4VramLayers READ qwen4VramLayers WRITE setQwen4VramLayers NOTIFY configChanged)
    Q_PROPERTY(bool qwen4Ple READ qwen4Ple WRITE setQwen4Ple NOTIFY configChanged)
    Q_PROPERTY(int qwen4Mtp READ qwen4Mtp WRITE setQwen4Mtp NOTIFY configChanged)
    Q_PROPERTY(int qwen4MtpVocab READ qwen4MtpVocab WRITE setQwen4MtpVocab NOTIFY configChanged)
    Q_PROPERTY(bool qwen4Dflash2 READ qwen4Dflash2 WRITE setQwen4Dflash2 NOTIFY configChanged)
    Q_PROPERTY(QString qwen4Dflash2Mode READ qwen4Dflash2Mode WRITE setQwen4Dflash2Mode NOTIFY configChanged)
    Q_PROPERTY(int qwen4Dflash2Vocab READ qwen4Dflash2Vocab WRITE setQwen4Dflash2Vocab NOTIFY configChanged)
    Q_PROPERTY(bool qwen4Lookup READ qwen4Lookup WRITE setQwen4Lookup NOTIFY configChanged)
    Q_PROPERTY(int qwen4PrefixRamMb READ qwen4PrefixRamMb WRITE setQwen4PrefixRamMb NOTIFY configChanged)
    Q_PROPERTY(QString qwen4PrefixDir READ qwen4PrefixDir WRITE setQwen4PrefixDir NOTIFY configChanged)
    Q_PROPERTY(double qwen4Temp READ qwen4Temp WRITE setQwen4Temp NOTIFY configChanged)
    Q_PROPERTY(double qwen4TopP READ qwen4TopP WRITE setQwen4TopP NOTIFY configChanged)
    Q_PROPERTY(double qwen4MinP READ qwen4MinP WRITE setQwen4MinP NOTIFY configChanged)
    Q_PROPERTY(int qwen4TopK READ qwen4TopK WRITE setQwen4TopK NOTIFY configChanged)
    Q_PROPERTY(double qwen4PresencePenalty READ qwen4PresencePenalty WRITE setQwen4PresencePenalty NOTIFY configChanged)
    Q_PROPERTY(int qwen4MaxThinkTokens READ qwen4MaxThinkTokens WRITE setQwen4MaxThinkTokens NOTIFY configChanged)
    Q_PROPERTY(bool qwen4Loop4hc READ qwen4Loop4hc WRITE setQwen4Loop4hc NOTIFY configChanged)
    Q_PROPERTY(int qwen4Loop4hcPasses READ qwen4Loop4hcPasses WRITE setQwen4Loop4hcPasses NOTIFY configChanged)
    Q_PROPERTY(bool qwen4Loop4hcSplit READ qwen4Loop4hcSplit WRITE setQwen4Loop4hcSplit NOTIFY configChanged)
    Q_PROPERTY(double qwen4Loop4hcCd READ qwen4Loop4hcCd WRITE setQwen4Loop4hcCd NOTIFY configChanged)
    Q_PROPERTY(bool qwen4Loop4hcMtpAdapter READ qwen4Loop4hcMtpAdapter WRITE setQwen4Loop4hcMtpAdapter NOTIFY configChanged)
    Q_PROPERTY(bool qwen4PrefillFp8 READ qwen4PrefillFp8 WRITE setQwen4PrefillFp8 NOTIFY configChanged)
    Q_PROPERTY(int qwen4MoeSpecBudget READ qwen4MoeSpecBudget WRITE setQwen4MoeSpecBudget NOTIFY configChanged)

    Q_PROPERTY(bool dirty READ dirty NOTIFY configChanged)
    Q_PROPERTY(QString configPath READ configPath CONSTANT)
    Q_PROPERTY(QString commandPreview READ commandPreview NOTIFY configChanged)
    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY statusChanged)
    Q_PROPERTY(bool hasError READ hasError NOTIFY statusChanged)

    Q_PROPERTY(QString serverState READ serverState NOTIFY serverChanged)
    Q_PROPERTY(QString runningSummary READ runningSummary NOTIFY serverChanged)
    Q_PROPERTY(QString serverLog READ serverLog NOTIFY serverChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY serverChanged)
    Q_PROPERTY(QString remoteHost READ remoteHost CONSTANT)

public:
    explicit Backend(const QString &configPath = {}, const QString &modelsDir = {},
                     const QString &logPath = {}, const QString &ensureScript = {},
                     bool enablePolling = true, const QString &remoteHost = {},
                     QObject *parent = nullptr);
    ~Backend() override;

    QVariantList presets() const;
    QString activePreset() const;
    bool isQwen4() const;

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

    QString qwen4Mode() const { return m_cfg.qwen4Mode; }
    QString qwen4Kv() const { return m_cfg.qwen4Kv; }
    QString qwen4Effort() const { return m_cfg.qwen4Effort; }
    bool qwen4Basin() const { return m_cfg.qwen4Basin; }
    int qwen4VramLayers() const { return m_cfg.qwen4VramLayers; }
    bool qwen4Ple() const { return m_cfg.qwen4Ple; }
    int qwen4Mtp() const { return m_cfg.qwen4Mtp; }
    int qwen4MtpVocab() const { return m_cfg.qwen4MtpVocab; }
    bool qwen4Dflash2() const { return m_cfg.qwen4Dflash2; }
    QString qwen4Dflash2Mode() const { return m_cfg.qwen4Dflash2Mode; }
    int qwen4Dflash2Vocab() const { return m_cfg.qwen4Dflash2Vocab; }
    bool qwen4Lookup() const { return m_cfg.qwen4Lookup; }
    int qwen4PrefixRamMb() const { return m_cfg.qwen4PrefixRamMb; }
    QString qwen4PrefixDir() const { return m_cfg.qwen4PrefixDir; }
    double qwen4Temp() const { return m_cfg.qwen4Temp; }
    double qwen4TopP() const { return m_cfg.qwen4TopP; }
    double qwen4MinP() const { return m_cfg.qwen4MinP; }
    int qwen4TopK() const { return m_cfg.qwen4TopK; }
    double qwen4PresencePenalty() const { return m_cfg.qwen4PresencePenalty; }
    int qwen4MaxThinkTokens() const { return m_cfg.qwen4MaxThinkTokens; }
    bool qwen4Loop4hc() const { return m_cfg.qwen4Loop4hc; }
    int qwen4Loop4hcPasses() const { return m_cfg.qwen4Loop4hcPasses; }
    bool qwen4Loop4hcSplit() const { return m_cfg.qwen4Loop4hcSplit; }
    double qwen4Loop4hcCd() const { return m_cfg.qwen4Loop4hcCd; }
    bool qwen4Loop4hcMtpAdapter() const { return m_cfg.qwen4Loop4hcMtpAdapter; }
    bool qwen4PrefillFp8() const { return m_cfg.qwen4PrefillFp8; }
    int qwen4MoeSpecBudget() const { return m_cfg.qwen4MoeSpecBudget; }

    bool dirty() const { return m_cfg != m_saved; }
    QString configPath() const { return m_configPath; }
    QString commandPreview() const;
    QString statusMessage() const { return m_statusMessage; }
    bool hasError() const { return m_hasError; }

    QString serverState() const { return m_serverState; }
    QString runningSummary() const { return m_runningSummary; }
    QString serverLog() const { return m_serverLog; }
    bool busy() const { return m_actionRunning; }
    QString remoteHost() const { return m_remoteHost; }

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

    void setQwen4Mode(const QString &v);
    void setQwen4Kv(const QString &v);
    void setQwen4Effort(const QString &v);
    void setQwen4Basin(bool v);
    void setQwen4VramLayers(int v);
    void setQwen4Ple(bool v);
    void setQwen4Mtp(int v);
    void setQwen4MtpVocab(int v);
    void setQwen4Dflash2(bool v);
    void setQwen4Dflash2Mode(const QString &v);
    void setQwen4Dflash2Vocab(int v);
    void setQwen4Lookup(bool v);
    void setQwen4PrefixRamMb(int v);
    void setQwen4PrefixDir(const QString &v);
    void setQwen4Temp(double v);
    void setQwen4TopP(double v);
    void setQwen4MinP(double v);
    void setQwen4TopK(int v);
    void setQwen4PresencePenalty(double v);
    void setQwen4MaxThinkTokens(int v);
    void setQwen4Loop4hc(bool v);
    void setQwen4Loop4hcPasses(int v);
    void setQwen4Loop4hcSplit(bool v);
    void setQwen4Loop4hcCd(double v);
    void setQwen4Loop4hcMtpAdapter(bool v);
    void setQwen4PrefillFp8(bool v);
    void setQwen4MoeSpecBudget(int v);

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
    enum class ActionKind { None, Start, Stop, Restart };

    void loadFromDisk();
    void setStatus(const QString &msg, bool error = false);
    void updateLogTail();
    void applyLogAndTelemetry(const QString &headText, const QString &tailText);
    void probeHealth();
    void launchEnsureProcess();
    void finishAction(bool ok, const QString &message);
    QString resolvedModelPath(const QString &id) const;
    QStringList sshArgs(const QString &remoteCmd) const;
    bool runRemoteSync(const QString &remoteCmd, QByteArray *stdoutOut = nullptr,
                       QByteArray *stderrOut = nullptr, const QByteArray &stdinData = {},
                       int timeoutMs = 8000) const;

    QString m_remoteHost;
    QString m_configPath;
    QString m_modelsDir;
    QString m_repoPriorsDir;
    QString m_qwen4PriorsDir;
    QString m_logPath;
    QString m_ensureScript;
    bool m_enablePolling = true;
    ActionKind m_actionKind = ActionKind::None;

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
