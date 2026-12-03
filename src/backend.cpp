#include "backend.h"

#include <QClipboard>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>
#include <cmath>

namespace {

QString shellQuoteValue(const QString &v) {
    // Values are written inside double-quoted bash default expressions after sanitizing.
    QString out = v;
    out.replace('\\', "\\\\");
    out.replace('"', "\\\"");
    out.replace('$', "\\$");
    out.replace('`', "\\`");
    out.remove('\n');
    out.remove('\r');
    return out;
}

QString unescapeShellValue(QString v) {
    v.replace("\\`", "`");
    v.replace("\\$", "$");
    v.replace("\\\"", "\"");
    v.replace("\\\\", "\\");
    return v;
}

bool almostEqual(double a, double b) {
    return std::abs(a - b) < 1e-4;
}

}  // namespace

bool SquidConfig::operator==(const SquidConfig &o) const {
    return model == o.model
        && uncensor == o.uncensor
        && prior == o.prior
        && ctx == o.ctx
        && maxOut == o.maxOut
        && basin == o.basin
        && kv == o.kv
        && localKv == o.localKv
        && n2Auto == o.n2Auto
        && n2Value == o.n2Value
        && fast == o.fast
        && mtp == o.mtp
        && demote == o.demote
        && port == o.port
        && basinResident == o.basinResident
        && basinCap == o.basinCap
        && almostEqual(basinAlpha, o.basinAlpha)
        && basinCofetch == o.basinCofetch
        && dsparkRing == o.dsparkRing
        && draftVocab == o.draftVocab
        && prefixStore == o.prefixStore
        && prefixCacheRamMb == o.prefixCacheRamMb
        && prefixCacheDiskMb == o.prefixCacheDiskMb
        && vision == o.vision
        && imageMaxTokens == o.imageMaxTokens
        && httpRecvTimeoutS == o.httpRecvTimeoutS
        && httpSendTimeoutS == o.httpSendTimeoutS;
}

Backend::Backend(const QString &configPath, const QString &modelsDir,
                 const QString &logPath, const QString &ensureScript,
                 bool enablePolling, QObject *parent)
    : QObject(parent),
      m_configPath(configPath.isEmpty()
                       ? QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + "/squidctl/env"
                       : configPath),
      m_modelsDir(modelsDir.isEmpty() ? QDir::homePath() + "/Work/models" : modelsDir),
      m_repoPriorsDir(modelsDir.isEmpty() ? QDir::homePath() + "/Work/squid5090/tools/decode-cache" : QString()),
      m_logPath(logPath.isEmpty() ? m_modelsDir + "/squid-server.log" : logPath),
      m_ensureScript(ensureScript.isEmpty() ? m_modelsDir + "/opencode-squid.sh" : ensureScript),
      m_enablePolling(enablePolling) {
    refreshModels();
    loadFromDisk();

    connect(&m_pgrepProc, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        const bool alive = (status == QProcess::NormalExit && code == 0);
        m_processAlive = alive;
        if (!alive) {
            m_httpHealthy = false;
            const QString next = m_actionRunning && m_serverState == "starting" ? "starting" : "stopped";
            if (m_serverState != next) {
                m_serverState = next;
                emit serverChanged();
            }
        } else {
            probeHealth();
        }
        updateLogTail();
    });

    connect(&m_actionProc, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        const QString errText = QString::fromUtf8(m_actionProc.readAllStandardError()).trimmed();
        const QString outText = QString::fromUtf8(m_actionProc.readAllStandardOutput()).trimmed();
        const bool ok = (status == QProcess::NormalExit && code == 0);
        if (ok) {
            finishAction(true, tr("Server is running on port %1").arg(m_cfg.port));
        } else {
            QString detail = !errText.isEmpty() ? errText.section('\n', -1) : outText.section('\n', -1);
            if (detail.isEmpty())
                detail = tr("Launcher exited with code %1").arg(code);
            finishAction(false, detail);
        }
        refreshStatus();
    });

    connect(&m_actionProc, &QProcess::errorOccurred, this, [this](QProcess::ProcessError) {
        finishAction(false, tr("Failed to run launcher: %1").arg(m_actionProc.errorString()));
        refreshStatus();
    });

    m_stopWaitTimer.setInterval(250);
    connect(&m_stopWaitTimer, &QTimer::timeout, this, [this] {
        ++m_stopWaitTicks;
        const bool stillAlive = (QProcess::execute("pgrep", {"-x", "squid5090"}) == 0);
        if (!stillAlive || m_stopWaitTicks >= 40) {
            m_stopWaitTimer.stop();
            m_stopWaitTicks = 0;
            if (stillAlive) {
                finishAction(false, tr("squid5090 did not exit within 10 seconds"));
                refreshStatus();
                return;
            }
            m_processAlive = false;
            m_httpHealthy = false;
            if (m_restartAfterStop) {
                m_restartAfterStop = false;
                launchEnsureProcess();
            } else {
                m_serverState = "stopped";
                finishAction(true, tr("Server stopped"));
                refreshStatus();
            }
        }
    });

    if (m_enablePolling) {
        m_pollTimer.setInterval(2000);
        connect(&m_pollTimer, &QTimer::timeout, this, &Backend::refreshStatus);
        m_pollTimer.start();
        refreshStatus();
    }
}

Backend::~Backend() {
    m_pollTimer.stop();
    m_stopWaitTimer.stop();
    if (m_pgrepProc.state() != QProcess::NotRunning) {
        m_pgrepProc.kill();
        m_pgrepProc.waitForFinished(500);
    }
    if (m_actionProc.state() != QProcess::NotRunning) {
        m_actionProc.kill();
        m_actionProc.waitForFinished(500);
    }
}

QVariantList Backend::presets() const {
    return {
        QVariantMap{
            {"id", "daily"},
            {"shortcut", "1"},
            {"name", tr("Daily Driver")},
            {"badge", tr("Recommended")},
            {"subtitle", tr("128K BasinKV + WHT-INT4 Local SWA")},
            {"metrics", tr("~91 tok/s @ 62K · 20/48 VRAM banks · 1.06 GiB host KV")},
            {"notes", tr("Best speed at every context length with virtually lossless quality.")}
        },
        QVariantMap{
            {"id", "long_session"},
            {"shortcut", "2"},
            {"name", tr("Long-Session / Big-Repo")},
            {"badge", "256K"},
            {"subtitle", tr("256K BasinKV + WHT-INT4 Local SWA")},
            {"metrics", tr("64.8 tok/s @ 198K · 20/48 VRAM banks · 2.13 GiB host KV")},
            {"notes", tr("Doubles context to 256K on 8 GB VRAM with flat decode speed.")}
        },
        QVariantMap{
            {"id", "dense"},
            {"shortcut", "3"},
            {"name", tr("Strictly Dense Global KV")},
            {"badge", tr("Zero Sparsity")},
            {"subtitle", tr("128K WHT-INT4 Global + WHT-INT4 Local SWA")},
            {"metrics", tr("~82 tok/s · 18/48 VRAM banks · 66.4 s cold 62K prefill")},
            {"notes", tr("Zero sparsity and fastest cold prefill; 2x lower NLL drift than plain Q4.")}
        },
        QVariantMap{
            {"id", "zero_loss"},
            {"shortcut", "4"},
            {"name", tr("Zero-Loss Local SWA")},
            {"badge", "BF16 SWA"},
            {"subtitle", tr("128K BasinKV + Exact BF16 Local SWA")},
            {"metrics", tr("88.0 tok/s @ 62K · +0.00017 NLL · 64 Bank-B slots")},
            {"notes", tr("BasinKV's 20/48 VRAM banks paired with exact BF16 on all 40 SWA visits.")}
        }
    };
}

QString Backend::activePreset() const {
    // Advanced overrides still stay under the matched preset only if core recommendation knobs match.
    const bool commonFast = m_cfg.fast && m_cfg.mtp == 7 && m_cfg.demote == 300;
    if (!commonFast)
        return "custom";

    const int n2 = effectiveN2();
    if (m_cfg.ctx == 131072 && m_cfg.basin && m_cfg.localKv == "wht_q4" && (m_cfg.n2Auto || n2 == 96))
        return "daily";
    if (m_cfg.ctx == 262144 && m_cfg.basin && m_cfg.localKv == "wht_q4" && (m_cfg.n2Auto || n2 == 80))
        return "long_session";
    if (m_cfg.ctx == 131072 && !m_cfg.basin && m_cfg.kv == "wht_q4" && m_cfg.localKv == "wht_q4" && n2 == 0)
        return "dense";
    if (m_cfg.ctx == 131072 && m_cfg.basin && m_cfg.localKv == "bf16" && (m_cfg.n2Auto || n2 == 64))
        return "zero_loss";

    return "custom";
}

int Backend::effectiveN2() const {
    if (!m_cfg.fast || !m_cfg.basin)
        return 0;
    if (!m_cfg.n2Auto)
        return m_cfg.n2Value;
    if (m_cfg.ctx > 131072)
        return m_cfg.localKv == "bf16" ? 48 : 80;
    return m_cfg.localKv == "bf16" ? 64 : 96;
}

QString Backend::resolvedModelPath(const QString &id) const {
    if (id == "inkblot")
        return m_modelsDir + "/inkblot-2-mini-uncensored-squid";
    if (id == "caveling")
        return m_modelsDir + "/caveling-2-mini-uncensored-squid";
    if (id == "base")
        return m_modelsDir + "/inkling-2-mini-uncensored-squid";
    if (id == "official")
        return m_modelsDir + "/inkling-2-mini-official";
    return id;
}

bool Backend::currentModelHasUncensor() const {
    return QFileInfo::exists(resolvedModelPath(m_cfg.model) + "/uncensor.safetensors");
}

void Backend::refreshModels() {
    struct KnownModel {
        const char *id;
        const char *dirName;
        const char *label;
        const char *source;
        const char *description;
    };
    const KnownModel known[] = {
        {"inkblot", "inkblot-2-mini-uncensored-squid", "Inkblot-2-Mini", "Ex0bit/Inkblot-2-mini",
         "327 BF16/FP32 loop-control/attn/router edits · 6/7 kv_problem_bench · 45% fewer thinking tokens"},
        {"caveling", "caveling-2-mini-uncensored-squid", "Caveling-2-Mini", "caveman-so/caveling-2-mini",
         "168 BF16 attention projection edits · ~43% fewer reasoning tokens"},
        {"base", "inkling-2-mini-uncensored-squid", "Inkling-2-Mini Uncensored", "thinkingmachines + AtomicChat",
         "Base Inkling-2-Mini checkpoint with AtomicChat rank-1 uncensor LoRA"},
        {"official", "inkling-2-mini-official", "Inkling-2-Mini Official", "thinkingmachines/Inkling-2-Mini",
         "Unmodified official checkpoint without uncensor projection"}
    };

    QVariantList modelList;
    QSet<QString> seenDirs;

    for (const auto &k : known) {
        const QString full = m_modelsDir + "/" + QString::fromLatin1(k.dirName);
        if (!QFileInfo::exists(full))
            continue;
        seenDirs.insert(QString::fromLatin1(k.dirName));
        modelList.append(QVariantMap{
            {"id", QString::fromUtf8(k.id)},
            {"label", QString::fromUtf8(k.label)},
            {"source", QString::fromUtf8(k.source)},
            {"description", QString::fromUtf8(k.description)},
            {"path", full},
            {"hasUncensor", QFileInfo::exists(full + "/uncensor.safetensors")}
        });
    }

    // Discover any additional checkpoint directories dropped into ~/Work/models.
    QDir dir(m_modelsDir);
    if (dir.exists()) {
        const auto entries = dir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
        for (const auto &fi : entries) {
            if (seenDirs.contains(fi.fileName()))
                continue;
            if (!QFileInfo::exists(fi.absoluteFilePath() + "/config.json"))
                continue;
            modelList.append(QVariantMap{
                {"id", fi.absoluteFilePath()},
                {"label", fi.fileName()},
                {"source", tr("Local checkpoint")},
                {"description", fi.absoluteFilePath()},
                {"path", fi.absoluteFilePath()},
                {"hasUncensor", QFileInfo::exists(fi.absoluteFilePath() + "/uncensor.safetensors")}
            });
        }
    }

    // Always ensure at least the default inkblot entry is listed even if modelsDir is empty.
    if (modelList.isEmpty()) {
        modelList.append(QVariantMap{
            {"id", "inkblot"},
            {"label", "Inkblot-2-Mini"},
            {"source", "Ex0bit/Inkblot-2-mini"},
            {"description", tr("Checkpoint directory not found in %1").arg(m_modelsDir)},
            {"path", resolvedModelPath("inkblot")},
            {"hasUncensor", false}
        });
    }

    QVariantList priorList;
    priorList.append(QVariantMap{
        {"id", "auto"},
        {"label", tr("Auto (match model)")},
        {"path", ""}
    });
    QSet<QString> seenBins;
    const QStringList priorDirs = m_repoPriorsDir.isEmpty()
        ? QStringList{m_modelsDir}
        : QStringList{m_modelsDir, m_repoPriorsDir};
    for (const QString &pdirPath : priorDirs) {
        QDir pdir(pdirPath);
        if (!pdir.exists())
            continue;
        const auto bins = pdir.entryInfoList({"*prior*.bin", "*.bin"}, QDir::Files, QDir::Name);
        for (const auto &fi : bins) {
            if (seenBins.contains(fi.fileName()))
                continue;
            seenBins.insert(fi.fileName());
            priorList.append(QVariantMap{
                {"id", fi.absoluteFilePath()},
                {"label", fi.fileName()},
                {"path", fi.absoluteFilePath()}
            });
        }
    }

    m_models = modelList;
    m_priors = priorList;
    emit modelsChanged();
    emit configChanged();
}

void Backend::loadFromDisk() {
    QFile file(m_configPath);
    if (file.open(QIODevice::ReadOnly)) {
        m_cfg = parseEnv(QString::fromUtf8(file.readAll()));
    } else {
        m_cfg = SquidConfig{};
    }
    m_saved = m_cfg;
    emit configChanged();
}

QString Backend::serializeEnv(const SquidConfig &cfg) {
    QStringList lines;
    lines << "# Managed by squidctl — sourced by ~/Work/models/run-squid.sh";
    lines << "# Explicit command-line env vars (e.g. CTX=262144 run-squid.sh) override these values.";
    lines << QString(": \"${MODEL:=%1}\"").arg(shellQuoteValue(cfg.model));
    lines << QString(": \"${UNCENSOR:=%1}\"").arg(cfg.uncensor ? "1" : "0");
    if (!cfg.prior.isEmpty() && cfg.prior != "auto")
        lines << QString(": \"${PRIOR:=%1}\"").arg(shellQuoteValue(cfg.prior));
    lines << QString(": \"${CTX:=%1}\"").arg(cfg.ctx);
    lines << QString(": \"${MAX_OUT:=%1}\"").arg(cfg.maxOut);
    lines << QString(": \"${BASIN:=%1}\"").arg(cfg.basin ? "1" : "0");
    lines << QString(": \"${KV:=%1}\"").arg(shellQuoteValue(cfg.kv));
    lines << QString(": \"${LOCAL_KV:=%1}\"").arg(shellQuoteValue(cfg.localKv));
    lines << QString(": \"${N2:=%1}\"").arg(cfg.n2Auto ? QString("auto") : QString::number(cfg.n2Value));
    lines << QString(": \"${FAST:=%1}\"").arg(cfg.fast ? "1" : "0");
    lines << QString(": \"${MTP:=%1}\"").arg(cfg.mtp);
    lines << QString(": \"${DEMOTE:=%1}\"").arg(cfg.demote);
    lines << QString(": \"${PORT:=%1}\"").arg(cfg.port);
    lines << QString("export SQUID_BASIN_RESIDENT=\"${SQUID_BASIN_RESIDENT:-%1}\"").arg(cfg.basinResident);
    lines << QString("export SQUID_BASIN_CAP=\"${SQUID_BASIN_CAP:-%1}\"").arg(cfg.basinCap);
    lines << QString("export SQUID_BASIN_ALPHA=\"${SQUID_BASIN_ALPHA:-%1}\"").arg(QString::number(cfg.basinAlpha, 'f', 2));
    lines << QString("export SQUID_BASIN_COFETCH=\"${SQUID_BASIN_COFETCH:-%1}\"").arg(cfg.basinCofetch ? "1" : "0");
    lines << QString("export SQUID_DSPARK_RING=\"${SQUID_DSPARK_RING:-%1}\"").arg(cfg.dsparkRing);
    lines << QString("export SQUID_DRAFT_VOCAB=\"${SQUID_DRAFT_VOCAB:-%1}\"").arg(shellQuoteValue(cfg.draftVocab));
    lines << QString("export SQUID_PREFIX_STORE=\"${SQUID_PREFIX_STORE:-%1}\"").arg(cfg.prefixStore ? "1" : "0");
    lines << QString("export SQUID_PREFIX_CACHE_RAM_MB=\"${SQUID_PREFIX_CACHE_RAM_MB:-%1}\"").arg(cfg.prefixCacheRamMb);
    lines << QString("export SQUID_PREFIX_CACHE_DISK_MB=\"${SQUID_PREFIX_CACHE_DISK_MB:-%1}\"").arg(cfg.prefixCacheDiskMb);
    lines << QString("export SQUID_VISION=\"${SQUID_VISION:-%1}\"").arg(cfg.vision ? "1" : "0");
    lines << QString("export SQUID_IMAGE_MAX_TOKENS=\"${SQUID_IMAGE_MAX_TOKENS:-%1}\"").arg(cfg.imageMaxTokens);
    lines << QString("export SQUID_HTTP_RECV_TIMEOUT_S=\"${SQUID_HTTP_RECV_TIMEOUT_S:-%1}\"").arg(cfg.httpRecvTimeoutS);
    lines << QString("export SQUID_HTTP_SEND_TIMEOUT_S=\"${SQUID_HTTP_SEND_TIMEOUT_S:-%1}\"").arg(cfg.httpSendTimeoutS);
    return lines.join('\n') + '\n';
}

SquidConfig Backend::parseEnv(const QString &text) {
    SquidConfig cfg;
    // Matches either : "${KEY:=VAL}" or export KEY="${KEY:-VAL}" or KEY=VAL.
    static const QRegularExpression defaultRe(R"(^\s*:\s*\"\$\{([A-Z0-9_]+):=([^\}]*)\}\")");
    static const QRegularExpression exportRe(R"(^\s*export\s+([A-Z0-9_]+)=\"\$\{\1:-([^\}]*)\}\")");
    static const QRegularExpression plainRe(R"(^\s*(?:export\s+)?([A-Z0-9_]+)=\"?([^\n\"]*)\"?)");

    const auto lines = text.split('\n');
    for (const auto &rawLine : lines) {
        const QString line = rawLine.trimmed();
        if (line.isEmpty() || line.startsWith('#'))
            continue;
        QString key, val;
        if (auto m = defaultRe.match(line); m.hasMatch()) {
            key = m.captured(1);
            val = unescapeShellValue(m.captured(2));
        } else if (auto m = exportRe.match(line); m.hasMatch()) {
            key = m.captured(1);
            val = unescapeShellValue(m.captured(2));
        } else if (auto m = plainRe.match(line); m.hasMatch()) {
            key = m.captured(1);
            val = unescapeShellValue(m.captured(2));
        } else {
            continue;
        }

        bool ok = false;
        if (key == "MODEL" && !val.isEmpty()) cfg.model = val;
        else if (key == "UNCENSOR") cfg.uncensor = (val != "0");
        else if (key == "PRIOR") cfg.prior = val.isEmpty() ? "auto" : val;
        else if (key == "CTX") { int n = val.toInt(&ok); if (ok && n >= 4096) cfg.ctx = n; }
        else if (key == "MAX_OUT") { int n = val.toInt(&ok); if (ok && n >= 1024 && n <= 131072) cfg.maxOut = n; }
        else if (key == "BASIN") cfg.basin = (val != "0");
        else if (key == "KV" && (val == "wht_q4" || val == "q4" || val == "fp8" || val == "bf16")) cfg.kv = val;
        else if (key == "LOCAL_KV" && (val == "wht_q4" || val == "q4" || val == "fp8" || val == "bf16")) cfg.localKv = val;
        else if (key == "N2") {
            if (val == "auto") {
                cfg.n2Auto = true;
            } else {
                int n = val.toInt(&ok);
                if (ok && n >= 0) {
                    cfg.n2Auto = false;
                    cfg.n2Value = n;
                }
            }
        }
        else if (key == "FAST") cfg.fast = (val != "0");
        else if (key == "MTP") { int n = val.toInt(&ok); if (ok && n >= 0 && n <= 7) cfg.mtp = n; }
        else if (key == "DEMOTE") { int n = val.toInt(&ok); if (ok && n >= 0) cfg.demote = n; }
        else if (key == "PORT") { int n = val.toInt(&ok); if (ok && n >= 1024 && n <= 65535) cfg.port = n; }
        else if (key == "SQUID_BASIN_RESIDENT") { int n = val.toInt(&ok); if (ok && n >= 512 && n <= 8192) cfg.basinResident = ((n + 255) / 256) * 256; }
        else if (key == "SQUID_BASIN_CAP") { int n = val.toInt(&ok); if (ok && n >= 1 && n <= 8) cfg.basinCap = n; }
        else if (key == "SQUID_BASIN_ALPHA") { double d = val.toDouble(&ok); if (ok && d >= 0.0 && d <= 1.0) cfg.basinAlpha = d; }
        else if (key == "SQUID_BASIN_COFETCH") cfg.basinCofetch = (val != "0");
        else if (key == "SQUID_DSPARK_RING") { int n = val.toInt(&ok); if (ok && n >= 0) cfg.dsparkRing = n; }
        else if (key == "SQUID_DRAFT_VOCAB" && (val == "auto" || val == "full")) cfg.draftVocab = val;
        else if (key == "SQUID_PREFIX_STORE") cfg.prefixStore = (val != "0");
        else if (key == "SQUID_PREFIX_CACHE_RAM_MB") { int n = val.toInt(&ok); if (ok && n >= 0 && n <= 65536) cfg.prefixCacheRamMb = n; }
        else if (key == "SQUID_PREFIX_CACHE_DISK_MB") { int n = val.toInt(&ok); if (ok && n >= 0 && n <= 262144) cfg.prefixCacheDiskMb = n; }
        else if (key == "SQUID_VISION") cfg.vision = (val != "0");
        else if (key == "SQUID_IMAGE_MAX_TOKENS") { int n = val.toInt(&ok); if (ok && n >= 64) cfg.imageMaxTokens = n; }
        else if (key == "SQUID_HTTP_RECV_TIMEOUT_S") { int n = val.toInt(&ok); if (ok && n >= 1 && n <= 3600) cfg.httpRecvTimeoutS = n; }
        else if (key == "SQUID_HTTP_SEND_TIMEOUT_S") { int n = val.toInt(&ok); if (ok && n >= 1 && n <= 3600) cfg.httpSendTimeoutS = n; }
    }
    return cfg;
}

QString Backend::commandPreview() const {
    QStringList env;
    env << QString("MODEL=%1").arg(m_cfg.model);
    if (!m_cfg.uncensor)
        env << "UNCENSOR=0";
    if (!m_cfg.prior.isEmpty() && m_cfg.prior != "auto")
        env << QString("PRIOR=%1").arg(m_cfg.prior);
    env << QString("CTX=%1").arg(m_cfg.ctx);
    if (m_cfg.maxOut != 65536)
        env << QString("MAX_OUT=%1").arg(m_cfg.maxOut);
    env << QString("BASIN=%1").arg(m_cfg.basin ? 1 : 0);
    if (!m_cfg.basin)
        env << QString("KV=%1").arg(m_cfg.kv);
    env << QString("LOCAL_KV=%1").arg(m_cfg.localKv);
    env << QString("N2=%1").arg(m_cfg.n2Auto ? QString("auto") : QString::number(m_cfg.n2Value));
    if (!m_cfg.fast)
        env << "FAST=0";
    env << QString("MTP=%1").arg(m_cfg.mtp);
    if (m_cfg.fast && m_cfg.demote != 300)
        env << QString("DEMOTE=%1").arg(m_cfg.demote);
    if (m_cfg.port != 8080)
        env << QString("PORT=%1").arg(m_cfg.port);

    if (m_cfg.basin) {
        if (m_cfg.basinResident != 2048) env << QString("SQUID_BASIN_RESIDENT=%1").arg(m_cfg.basinResident);
        if (m_cfg.basinCap != 8) env << QString("SQUID_BASIN_CAP=%1").arg(m_cfg.basinCap);
        if (!almostEqual(m_cfg.basinAlpha, 0.25)) env << QString("SQUID_BASIN_ALPHA=%1").arg(QString::number(m_cfg.basinAlpha, 'f', 2));
        if (!m_cfg.basinCofetch) env << "SQUID_BASIN_COFETCH=0";
    }
    if (m_cfg.dsparkRing != 16384) env << QString("SQUID_DSPARK_RING=%1").arg(m_cfg.dsparkRing);
    if (m_cfg.draftVocab != "auto") env << QString("SQUID_DRAFT_VOCAB=%1").arg(m_cfg.draftVocab);
    if (!m_cfg.prefixStore) env << "SQUID_PREFIX_STORE=0";
    if (m_cfg.prefixStore && m_cfg.prefixCacheRamMb != 4096) env << QString("SQUID_PREFIX_CACHE_RAM_MB=%1").arg(m_cfg.prefixCacheRamMb);
    if (m_cfg.prefixStore && m_cfg.prefixCacheDiskMb != 16384) env << QString("SQUID_PREFIX_CACHE_DISK_MB=%1").arg(m_cfg.prefixCacheDiskMb);
    if (!m_cfg.vision) env << "SQUID_VISION=0";
    if (m_cfg.vision && m_cfg.imageMaxTokens != 1600) env << QString("SQUID_IMAGE_MAX_TOKENS=%1").arg(m_cfg.imageMaxTokens);
    if (m_cfg.httpRecvTimeoutS != 10) env << QString("SQUID_HTTP_RECV_TIMEOUT_S=%1").arg(m_cfg.httpRecvTimeoutS);
    if (m_cfg.httpSendTimeoutS != 30) env << QString("SQUID_HTTP_SEND_TIMEOUT_S=%1").arg(m_cfg.httpSendTimeoutS);

    return env.join(' ') + " ~/Work/models/run-squid.sh";
}

void Backend::applyPreset(const QString &presetId) {
    // Switching a recommendation preset keeps the chosen model, uncensor, prior, and port intact.
    if (presetId == "daily") {
        m_cfg.ctx = 131072;
        m_cfg.basin = true;
        m_cfg.kv = "wht_q4";
        m_cfg.localKv = "wht_q4";
        m_cfg.n2Auto = true;
        m_cfg.n2Value = 96;
        m_cfg.fast = true;
        m_cfg.mtp = 7;
        m_cfg.demote = 300;
        m_cfg.basinResident = 2048;
        m_cfg.basinCap = 8;
        m_cfg.basinAlpha = 0.25;
        m_cfg.basinCofetch = true;
        m_cfg.dsparkRing = 16384;
    } else if (presetId == "long_session") {
        m_cfg.ctx = 262144;
        m_cfg.basin = true;
        m_cfg.kv = "wht_q4";
        m_cfg.localKv = "wht_q4";
        m_cfg.n2Auto = false;
        m_cfg.n2Value = 80;
        m_cfg.fast = true;
        m_cfg.mtp = 7;
        m_cfg.demote = 300;
        m_cfg.basinResident = 2048;
        m_cfg.basinCap = 8;
        m_cfg.basinAlpha = 0.25;
        m_cfg.basinCofetch = true;
        m_cfg.dsparkRing = 16384;
    } else if (presetId == "dense") {
        m_cfg.ctx = 131072;
        m_cfg.basin = false;
        m_cfg.kv = "wht_q4";
        m_cfg.localKv = "wht_q4";
        m_cfg.n2Auto = false;
        m_cfg.n2Value = 0;
        m_cfg.fast = true;
        m_cfg.mtp = 7;
        m_cfg.demote = 300;
        m_cfg.dsparkRing = 16384;
    } else if (presetId == "zero_loss") {
        m_cfg.ctx = 131072;
        m_cfg.basin = true;
        m_cfg.kv = "wht_q4";
        m_cfg.localKv = "bf16";
        m_cfg.n2Auto = false;
        m_cfg.n2Value = 64;
        m_cfg.fast = true;
        m_cfg.mtp = 7;
        m_cfg.demote = 300;
        m_cfg.basinResident = 2048;
        m_cfg.basinCap = 8;
        m_cfg.basinAlpha = 0.25;
        m_cfg.basinCofetch = true;
        m_cfg.dsparkRing = 16384;
    } else {
        return;
    }

    emit configChanged();
    setStatus(tr("Selected preset: %1").arg(presetId));
}

void Backend::resetDefaults() {
    m_cfg = SquidConfig{};
    emit configChanged();
    setStatus(tr("Reset to Daily Driver defaults (Inkblot-2-Mini)"));
}

bool Backend::save() {
    const QFileInfo fi(m_configPath);
    QDir().mkpath(fi.absolutePath());

    // Write atomically via QSaveFile so run-squid.sh never reads a truncated env file.
    QSaveFile file(m_configPath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        setStatus(tr("Could not write %1: %2").arg(m_configPath, file.errorString()), true);
        return false;
    }
    const QByteArray payload = serializeEnv(m_cfg).toUtf8();
    if (file.write(payload) != payload.size() || !file.commit()) {
        setStatus(tr("Failed to save %1: %2").arg(m_configPath, file.errorString()), true);
        return false;
    }
    m_saved = m_cfg;
    emit configChanged();
    setStatus(tr("Saved configuration to %1").arg(m_configPath));
    return true;
}

void Backend::startServer() {
    if (m_actionRunning)
        return;
    if (dirty() && !save())
        return;
    if (!QFileInfo::exists(m_ensureScript)) {
        setStatus(tr("Launcher script not found: %1").arg(m_ensureScript), true);
        return;
    }
    m_actionRunning = true;
    m_restartAfterStop = false;
    emit serverChanged();
    launchEnsureProcess();
}

void Backend::stopServer() {
    if (m_actionRunning)
        return;
    m_actionRunning = true;
    m_restartAfterStop = false;
    m_serverState = "stopping";
    emit serverChanged();
    setStatus(tr("Stopping squid5090..."));

    QProcess::execute("pkill", {"-x", "squid5090"});
    m_stopWaitTicks = 0;
    m_stopWaitTimer.start();
}

void Backend::applyAndRestart() {
    if (m_actionRunning)
        return;
    if (!save())
        return;
    if (!QFileInfo::exists(m_ensureScript)) {
        setStatus(tr("Saved config, but launcher script not found: %1").arg(m_ensureScript), true);
        return;
    }

    m_actionRunning = true;
    const bool runningNow = (QProcess::execute("pgrep", {"-x", "squid5090"}) == 0);
    if (runningNow) {
        m_restartAfterStop = true;
        m_serverState = "stopping";
        emit serverChanged();
        setStatus(tr("Restarting squid5090 with new settings..."));
        QProcess::execute("pkill", {"-x", "squid5090"});
        m_stopWaitTicks = 0;
        m_stopWaitTimer.start();
    } else {
        m_restartAfterStop = false;
        launchEnsureProcess();
    }
}

void Backend::launchEnsureProcess() {
    m_serverState = "starting";
    emit serverChanged();
    setStatus(tr("Starting squid5090 (~20 s load)..."));

    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert("SQUID_TOOL", "lan");
    env.insert("SQUID_PORT", QString::number(m_cfg.port));
    m_actionProc.setProcessEnvironment(env);
    m_actionProc.start(m_ensureScript, {"__ensure"});
}

void Backend::finishAction(bool ok, const QString &message) {
    m_actionRunning = false;
    m_restartAfterStop = false;
    if (!ok && m_serverState == "starting")
        m_serverState = "stopped";
    emit serverChanged();
    setStatus(message, !ok);
}

void Backend::refreshStatus() {
    if (m_pgrepProc.state() == QProcess::NotRunning)
        m_pgrepProc.start("pgrep", {"-x", "squid5090"});
    updateLogTail();
}

void Backend::probeHealth() {
    QNetworkRequest req(QUrl(QString("http://127.0.0.1:%1/v1/models").arg(m_cfg.port)));
    req.setTransferTimeout(800);
    auto *reply = m_net.get(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        const bool ok = (reply->error() == QNetworkReply::NoError);
        reply->deleteLater();
        m_httpHealthy = ok;
        QString next = m_serverState;
        if (m_actionRunning && m_serverState == "stopping")
            next = "stopping";
        else if (m_processAlive && ok)
            next = "running";
        else if (m_processAlive)
            next = "starting";
        else
            next = "stopped";
        if (next != m_serverState) {
            m_serverState = next;
            emit serverChanged();
        }
    });
}

void Backend::updateLogTail() {
    QFile file(m_logPath);
    if (!file.open(QIODevice::ReadOnly)) {
        if (!m_serverLog.isEmpty()) {
            m_serverLog.clear();
            m_runningSummary.clear();
            emit serverChanged();
        }
        return;
    }

    // Startup telemetry sits at the start of squid-server.log (truncated on each launch),
    // while the tail holds recent request logs; read both so telemetry stays visible on long runs.
    const qint64 headBytes = 8192;
    const QString headText = QString::fromUtf8(file.read(headBytes));

    const qint64 maxTailBytes = 16384;
    QString text;
    if (file.size() <= headBytes) {
        text = headText;
    } else {
        if (file.size() > maxTailBytes)
            file.seek(file.size() - maxTailBytes);
        else
            file.seek(0);
        text = QString::fromUtf8(file.readAll());
    }

    const QString telemetrySource = headText + "\n" + text;

    // Extract concise runtime telemetry from the latest startup lines.
    QStringList parts;
    static const QRegularExpression banksRe(R"(\[weights\] Experts:\s*(\d+/\d+ banks in VRAM))");
    static const QRegularExpression freeRe(R"(\[mem\] VRAM free after init:\s*(\d+ MiB))");
    static const QRegularExpression localRe(R"(\[kv\] sliding-window visits:\s*(\S+))");
    static const QRegularExpression basinRe(R"(\[basin\] Sparse bulk KV ON)");
    static const QRegularExpression ctxRe(R"(\[engine\] Initialized max_ctx=(\d+)\s*\|\s*kv=(\S+))");

    auto lastMatch = [&](const QRegularExpression &re) {
        QRegularExpressionMatch last;
        auto it = re.globalMatch(telemetrySource);
        while (it.hasNext())
            last = it.next();
        return last;
    };

    if (auto m = lastMatch(ctxRe); m.hasMatch()) {
        const int c = m.captured(1).toInt();
        parts << QString("%1K ctx").arg(c / 1024);
        if (lastMatch(basinRe).hasMatch())
            parts << "BasinKV";
        else
            parts << QString("dense %1").arg(m.captured(2));
    }
    if (auto m = lastMatch(localRe); m.hasMatch())
        parts << QString("SWA %1").arg(m.captured(1));
    if (auto m = lastMatch(banksRe); m.hasMatch())
        parts << m.captured(1);
    if (auto m = lastMatch(freeRe); m.hasMatch())
        parts << QString("%1 free").arg(m.captured(1));

    const QString summary = parts.join(" · ");
    if (text != m_serverLog || summary != m_runningSummary) {
        m_serverLog = text;
        m_runningSummary = summary;
        emit serverChanged();
    }
}

void Backend::copyCommand() {
    if (auto *cb = QGuiApplication::clipboard()) {
        cb->setText(commandPreview());
        setStatus(tr("Copied launch command to clipboard"));
    }
}

void Backend::setStatus(const QString &msg, bool error) {
    m_statusMessage = msg;
    m_hasError = error;
    emit statusChanged();
}

void Backend::setModel(const QString &v) {
    if (m_cfg.model == v) return;
    m_cfg.model = v;
    emit configChanged();
}
void Backend::setUncensor(bool v) {
    if (m_cfg.uncensor == v) return;
    m_cfg.uncensor = v;
    emit configChanged();
}
void Backend::setPrior(const QString &v) {
    if (m_cfg.prior == v) return;
    m_cfg.prior = v;
    emit configChanged();
}
void Backend::setCtx(int v) {
    v = qBound(4096, v, 262144);
    if (m_cfg.ctx == v) return;
    m_cfg.ctx = v;
    emit configChanged();
}
void Backend::setMaxOut(int v) {
    v = qBound(1024, v, 131072);
    if (m_cfg.maxOut == v) return;
    m_cfg.maxOut = v;
    emit configChanged();
}
void Backend::setBasin(bool v) {
    if (m_cfg.basin == v) return;
    m_cfg.basin = v;
    emit configChanged();
}
void Backend::setKv(const QString &v) {
    if (m_cfg.kv == v) return;
    m_cfg.kv = v;
    emit configChanged();
}
void Backend::setLocalKv(const QString &v) {
    if (m_cfg.localKv == v) return;
    m_cfg.localKv = v;
    emit configChanged();
}
void Backend::setN2Auto(bool v) {
    if (m_cfg.n2Auto == v) return;
    m_cfg.n2Auto = v;
    emit configChanged();
}
void Backend::setN2Value(int v) {
    v = qBound(0, v, 256);
    if (m_cfg.n2Value == v) return;
    m_cfg.n2Value = v;
    emit configChanged();
}
void Backend::setFast(bool v) {
    if (m_cfg.fast == v) return;
    m_cfg.fast = v;
    // Match run-squid.sh default: GPU-only path defaults MTP to 0.
    m_cfg.mtp = v ? 7 : 0;
    emit configChanged();
}
void Backend::setMtp(int v) {
    v = qBound(0, v, 7);
    if (m_cfg.mtp == v) return;
    m_cfg.mtp = v;
    emit configChanged();
}
void Backend::setDemote(int v) {
    v = qBound(0, v, 600);
    if (m_cfg.demote == v) return;
    m_cfg.demote = v;
    emit configChanged();
}
void Backend::setPort(int v) {
    v = qBound(1024, v, 65535);
    if (m_cfg.port == v) return;
    m_cfg.port = v;
    emit configChanged();
}
void Backend::setBasinResident(int v) {
    // Match src/basin_kv.zig: clamped to 512..8192 and rounded up to a multiple of 256.
    const int clamped = qBound(512, v, 8192);
    v = ((clamped + 255) / 256) * 256;
    if (m_cfg.basinResident == v) return;
    m_cfg.basinResident = v;
    emit configChanged();
}
void Backend::setBasinCap(int v) {
    v = qBound(1, v, 8);
    if (m_cfg.basinCap == v) return;
    m_cfg.basinCap = v;
    emit configChanged();
}
void Backend::setBasinAlpha(double v) {
    v = qBound(0.0, v, 1.0);
    if (almostEqual(m_cfg.basinAlpha, v)) return;
    m_cfg.basinAlpha = v;
    emit configChanged();
}
void Backend::setBasinCofetch(bool v) {
    if (m_cfg.basinCofetch == v) return;
    m_cfg.basinCofetch = v;
    emit configChanged();
}
void Backend::setDsparkRing(int v) {
    v = qBound(0, v, 262144);
    if (m_cfg.dsparkRing == v) return;
    m_cfg.dsparkRing = v;
    emit configChanged();
}
void Backend::setDraftVocab(const QString &v) {
    if (m_cfg.draftVocab == v) return;
    m_cfg.draftVocab = v;
    emit configChanged();
}
void Backend::setPrefixStore(bool v) {
    if (m_cfg.prefixStore == v) return;
    m_cfg.prefixStore = v;
    emit configChanged();
}
void Backend::setPrefixCacheRamMb(int v) {
    v = qBound(0, v, 65536);
    if (m_cfg.prefixCacheRamMb == v) return;
    m_cfg.prefixCacheRamMb = v;
    emit configChanged();
}
void Backend::setPrefixCacheDiskMb(int v) {
    v = qBound(0, v, 262144);
    if (m_cfg.prefixCacheDiskMb == v) return;
    m_cfg.prefixCacheDiskMb = v;
    emit configChanged();
}
void Backend::setVision(bool v) {
    if (m_cfg.vision == v) return;
    m_cfg.vision = v;
    emit configChanged();
}
void Backend::setImageMaxTokens(int v) {
    v = qBound(64, v, 4096);
    if (m_cfg.imageMaxTokens == v) return;
    m_cfg.imageMaxTokens = v;
    emit configChanged();
}
void Backend::setHttpRecvTimeoutS(int v) {
    v = qBound(1, v, 3600);
    if (m_cfg.httpRecvTimeoutS == v) return;
    m_cfg.httpRecvTimeoutS = v;
    emit configChanged();
}
void Backend::setHttpSendTimeoutS(int v) {
    v = qBound(1, v, 3600);
    if (m_cfg.httpSendTimeoutS == v) return;
    m_cfg.httpSendTimeoutS = v;
    emit configChanged();
}
