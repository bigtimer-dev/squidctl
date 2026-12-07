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

QString shSingleQuote(const QString &s) {
    QString out = s;
    out.replace('\'', "'\\''");
    return '\'' + out + '\'';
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
        && httpSendTimeoutS == o.httpSendTimeoutS
        && qwen4Mode == o.qwen4Mode
        && qwen4Kv == o.qwen4Kv
        && qwen4Effort == o.qwen4Effort
        && qwen4Basin == o.qwen4Basin
        && qwen4VramLayers == o.qwen4VramLayers
        && qwen4Ple == o.qwen4Ple
        && qwen4Mtp == o.qwen4Mtp
        && qwen4MtpVocab == o.qwen4MtpVocab
        && qwen4Dflash2 == o.qwen4Dflash2
        && qwen4Dflash2Mode == o.qwen4Dflash2Mode
        && qwen4Dflash2Vocab == o.qwen4Dflash2Vocab
        && qwen4Lookup == o.qwen4Lookup
        && qwen4PrefixRamMb == o.qwen4PrefixRamMb
        && qwen4PrefixDir == o.qwen4PrefixDir
        && almostEqual(qwen4Temp, o.qwen4Temp)
        && almostEqual(qwen4TopP, o.qwen4TopP)
        && almostEqual(qwen4MinP, o.qwen4MinP)
        && qwen4TopK == o.qwen4TopK
        && almostEqual(qwen4PresencePenalty, o.qwen4PresencePenalty)
        && qwen4MaxThinkTokens == o.qwen4MaxThinkTokens
        && qwen4Loop4hc == o.qwen4Loop4hc
        && qwen4Loop4hcPasses == o.qwen4Loop4hcPasses
        && qwen4Loop4hcSplit == o.qwen4Loop4hcSplit
        && almostEqual(qwen4Loop4hcCd, o.qwen4Loop4hcCd)
        && qwen4Loop4hcMtpAdapter == o.qwen4Loop4hcMtpAdapter
        && qwen4PrefillFp8 == o.qwen4PrefillFp8
        && qwen4MoeSpecBudget == o.qwen4MoeSpecBudget;
}

Backend::Backend(const QString &configPath, const QString &modelsDir,
                 const QString &logPath, const QString &ensureScript,
                 bool enablePolling, const QString &remoteHost, QObject *parent)
    : QObject(parent),
      m_remoteHost(remoteHost.trimmed()),
      m_enablePolling(enablePolling) {
    if (m_remoteHost.isEmpty()) {
        m_configPath = configPath.isEmpty()
            ? QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + "/squidctl/env"
            : configPath;
        m_modelsDir = modelsDir.isEmpty() ? QDir::homePath() + "/Work/models" : modelsDir;
        m_repoPriorsDir = modelsDir.isEmpty() ? QDir::homePath() + "/Work/squid5090/tools/decode-cache" : QString();
        m_qwen4PriorsDir = modelsDir.isEmpty() ? QDir::homePath() + "/Work/squid-qwen4/tools/decode-cache" : QString();
        m_logPath = logPath.isEmpty() ? m_modelsDir + "/squid-server.log" : logPath;
        m_ensureScript = ensureScript.isEmpty() ? m_modelsDir + "/opencode-squid.sh" : ensureScript;
    } else {
        QString remoteHome = "~";
        QByteArray out;
        if (runRemoteSync("printf '%s' \"$HOME\"", &out, nullptr, {}, 5000)) {
            const QString h = QString::fromUtf8(out).trimmed();
            if (h.startsWith('/'))
                remoteHome = h;
        }
        m_configPath = configPath.isEmpty() ? remoteHome + "/.config/squidctl/env" : configPath;
        m_modelsDir = modelsDir.isEmpty() ? remoteHome + "/Work/models" : modelsDir;
        m_repoPriorsDir = modelsDir.isEmpty() ? remoteHome + "/Work/squid5090/tools/decode-cache" : QString();
        m_qwen4PriorsDir = modelsDir.isEmpty() ? remoteHome + "/Work/squid-qwen4/tools/decode-cache" : QString();
        m_logPath = logPath.isEmpty() ? m_modelsDir + "/squid-server.log" : logPath;
        m_ensureScript = ensureScript.isEmpty() ? m_modelsDir + "/opencode-squid.sh" : ensureScript;
    }

    refreshModels();
    loadFromDisk();

    connect(&m_pgrepProc, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        if (!m_remoteHost.isEmpty()) {
            const QByteArray raw = m_pgrepProc.readAllStandardOutput();
            if (status != QProcess::NormalExit || code != 0) {
                m_processAlive = false;
                m_httpHealthy = false;
                if (m_serverState != "stopped" && !m_actionRunning) {
                    m_serverState = "stopped";
                    emit serverChanged();
                }
                return;
            }
            const QString text = QString::fromUtf8(raw);
            static const QString headMark = "\n---SQUIDCTL-HEAD---\n";
            static const QString tailMark = "\n---SQUIDCTL-TAIL---\n";
            const int hi = text.indexOf(headMark);
            const int ti = text.indexOf(tailMark);
            const QString headerPart = hi >= 0 ? text.left(hi) : text;
            const bool alive = headerPart.contains("ALIVE=1");
            const bool healthy = headerPart.contains("HEALTHY=1");
            m_processAlive = alive;
            m_httpHealthy = healthy;

            QString next = m_serverState;
            if (m_actionRunning && m_serverState == "stopping")
                next = "stopping";
            else if (m_actionRunning && m_serverState == "starting" && !healthy)
                next = "starting";
            else if (alive && healthy)
                next = "running";
            else if (alive)
                next = "starting";
            else
                next = "stopped";
            if (next != m_serverState) {
                m_serverState = next;
                emit serverChanged();
            }

            if (hi >= 0 && ti > hi) {
                const QString headText = text.mid(hi + headMark.size(), ti - (hi + headMark.size()));
                const QString tailText = text.mid(ti + tailMark.size());
                applyLogAndTelemetry(headText, tailText);
            }
            return;
        }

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
        const ActionKind kind = m_actionKind;
        m_actionKind = ActionKind::None;
        if (ok) {
            if (kind == ActionKind::Stop) {
                m_processAlive = false;
                m_httpHealthy = false;
                m_serverState = "stopped";
                finishAction(true, tr("Server stopped"));
            } else {
                finishAction(true, tr("Server is running on port %1").arg(m_cfg.port));
            }
        } else {
            QString detail = !errText.isEmpty() ? errText.section('\n', -1) : outText.section('\n', -1);
            if (detail.isEmpty())
                detail = tr("Launcher exited with code %1").arg(code);
            finishAction(false, detail);
        }
        refreshStatus();
    });

    connect(&m_actionProc, &QProcess::errorOccurred, this, [this](QProcess::ProcessError) {
        m_actionKind = ActionKind::None;
        finishAction(false, tr("Failed to run launcher: %1").arg(m_actionProc.errorString()));
        refreshStatus();
    });

    m_stopWaitTimer.setInterval(250);
    connect(&m_stopWaitTimer, &QTimer::timeout, this, [this] {
        ++m_stopWaitTicks;
        const bool stillAlive = (QProcess::execute("pgrep", {"-x", "squid5090|squid-qwen4"}) == 0);
        if (!stillAlive || m_stopWaitTicks >= 40) {
            m_stopWaitTimer.stop();
            m_stopWaitTicks = 0;
            if (stillAlive) {
                finishAction(false, tr("Engine did not exit within 10 seconds"));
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

bool Backend::isQwen4() const {
    if (m_cfg.model == "qwen4" || m_cfg.model == "qwen4-35b-a3b"
        || m_cfg.model == "qwen4-obliterated" || m_cfg.model == "qwen4-35b-a3b-obliterated")
        return true;
    for (const QVariant &v : m_models) {
        const QVariantMap m = v.toMap();
        if (m.value("id").toString() == m_cfg.model)
            return m.value("engine").toString() == "squid-qwen4";
    }
    if (m_remoteHost.isEmpty())
        return QFileInfo::exists(resolvedModelPath(m_cfg.model) + "/qwen4-model.safetensors");
    return false;
}

QVariantList Backend::presets() const {
    if (isQwen4()) {
        const bool oblit = (m_cfg.model == "qwen4-obliterated" || m_cfg.model == "qwen4-35b-a3b-obliterated");
        if (oblit) {
            return {
                QVariantMap{
                    {"id", "qwen4_daily"},
                    {"shortcut", "1"},
                    {"name", tr("Daily Driver (DealignAI Uncensored)")},
                    {"badge", tr("Recommended")},
                    {"subtitle", tr("128K VRAM Q4 KV + NVFP4 + DFlash 2 BlockVer + FP8 Prefill · pres=1.0")},
                    {"metrics", tr("142–196 tok/s · 142–153 tok/s @ 64K · 1.20–1.29K prefill · 12.1 s load")},
                    {"notes", tr("DFlash 2 block-8 adaptive draft with lossless Block Verification (+4–6% stochastic), cp.async fused TC NVFP4, Ada FP8 prefill, v2blend prior + bulk Bank-A, and ThinkGuard.")}
                },
                QVariantMap{
                    {"id", "qwen4_instant"},
                    {"shortcut", "2"},
                    {"name", tr("Fast Instant Reply")},
                    {"badge", tr("No Think")},
                    {"subtitle", tr("128K VRAM Q4 KV + NVFP4 + DFlash 2 + Lookup · effort=off · pres=1.0")},
                    {"metrics", tr("142–196 tok/s code (95% HumanEval) · zero thinking delay · 3,095 cached")},
                    {"notes", tr("Disables default thinking block for instant replies and coding (196 tok/s HumanEval exact; optional MoE-Spec Budget=12 hits 206 tok/s). For multi-step `-O2` decompilation, prefer Preset 5.")}
                },
                QVariantMap{
                    {"id", "qwen4_quality"},
                    {"shortcut", "3"},
                    {"name", tr("High-Precision FP8 + BF16 KV")},
                    {"badge", tr("Max Accuracy")},
                    {"subtitle", tr("64K Exact BF16 QSA KV + FP8 Dense + MTP · pres=1.0 · ThinkGuard")},
                    {"metrics", tr("~55–68 tok/s w/ MTP · zero KV quantization drift · 64K context")},
                    {"notes", tr("Lossless BF16 KV on all 10 QSA layers paired with FP8 dense projections, host-MoE MTP, and ThinkGuard anti-loop protection.")}
                },
                QVariantMap{
                    {"id", "qwen4_ultralong"},
                    {"shortcut", "4"},
                    {"name", tr("Ultra-Long 256K BasinQSA")},
                    {"badge", "256K+"},
                    {"subtitle", tr("256K Host-Backed QSA KV + NVFP4 + MTP · pres=1.0 · ThinkGuard")},
                    {"metrics", tr("256K–1M context on 8 GB VRAM · ~3,300+ cached experts · MTP+Lookup")},
                    {"notes", tr("Moves cold QSA KV into pinned RAM for 256K–1M sessions with host-MoE MTP and ThinkGuard loop protection.")}
                },
                QVariantMap{
                    {"id", "qwen4_decompile"},
                    {"shortcut", "5"},
                    {"name", tr("Decompile & Code Understanding")},
                    {"badge", tr("RE / Code")},
                    {"subtitle", tr("128K Q4 KV + NVFP4 + MTP · effort=low · think≤2048 · pres=1.0 · max_out=16K")},
                    {"metrics", tr("~78–85 tok/s · 4/5 DecompileBench (100% T1–T4 -O0/-O2) · zero loops")},
                    {"notes", tr("Benchmarked best setup for binary decompilation & code analysis in pi (pair with ghidra-decomp + fast-decompile skill): low effort + 2048-tok ThinkGuard + presence_penalty=1.0 + 16K cap.")}
                }
            };
        }
        return {
            QVariantMap{
                {"id", "qwen4_daily"},
                {"shortcut", "1"},
                {"name", tr("Daily Driver")},
                {"badge", tr("Recommended")},
                {"subtitle", tr("128K VRAM Q4 KV + NVFP4 + DFlash 2 BlockVer + FP8 Prefill · pres=1.0")},
                {"metrics", tr("142–196 tok/s code/math · 142–153 tok/s @ 64K · 1.20–1.29K prefill · 12.1 s load")},
                {"notes", tr("Best zero-loss speed & accuracy: DFlash 2 block-8 with lossless Block Verification, cp.async fused TC NVFP4, Ada FP8 prefill, bulk post-prefill Bank-A, native vision, PrefixStore, and 128K context.")}
            },
            QVariantMap{
                {"id", "qwen4_instant"},
                {"shortcut", "2"},
                {"name", tr("Fast Instant Reply")},
                {"badge", tr("No Think")},
                {"subtitle", tr("128K VRAM Q4 KV + NVFP4 + DFlash 2 + effort=off · pres=1.0")},
                {"metrics", tr("142–196 tok/s code (95% HumanEval) · zero thinking delay · 3,095 cached")},
                {"notes", tr("Disables default thinking block for instant coding & replies (196 tok/s HumanEval exact; optional MoE-Spec Budget=12 hits 206 tok/s). For multi-step `-O2` decompilation, use Preset 5.")}
            },
            QVariantMap{
                {"id", "qwen4_quality"},
                {"shortcut", "3"},
                {"name", tr("High-Precision FP8 + BF16 KV")},
                {"badge", tr("Max Accuracy")},
                {"subtitle", tr("64K Exact BF16 QSA KV + FP8 Dense + Host-MoE MTP · pres=1.0")},
                {"metrics", tr("~55–68 tok/s w/ MTP · zero KV quantization drift · 64K context")},
                {"notes", tr("Lossless BF16 KV on all 10 QSA layers paired with FP8 dense projections, host-MoE MTP, and ThinkGuard loop protection.")}
            },
            QVariantMap{
                {"id", "qwen4_ultralong"},
                {"shortcut", "4"},
                {"name", tr("Ultra-Long 256K BasinQSA")},
                {"badge", "256K+"},
                {"subtitle", tr("256K Host-Backed QSA KV + NVFP4 Dense + Host-MoE MTP · pres=1.0")},
                {"metrics", tr("256K–1M context on 8 GB VRAM · ~3,300+ cached experts · MTP+Lookup")},
                {"notes", tr("Moves cold QSA KV into pinned RAM for 256K–1M sessions with host-MoE MTP and ThinkGuard loop protection.")}
            },
            QVariantMap{
                {"id", "qwen4_decompile"},
                {"shortcut", "5"},
                {"name", tr("Decompile & Code Understanding")},
                {"badge", tr("RE / Code")},
                {"subtitle", tr("128K Q4 KV + NVFP4 + MTP · effort=low · think≤2048 · pres=1.0 · max_out=16K")},
                {"metrics", tr("~78–85 tok/s · 4/5 DecompileBench (100% T1–T4 -O0/-O2) · zero loops")},
                {"notes", tr("Benchmarked best setup for binary decompilation & code analysis in pi (pair with ghidra-decomp + fast-decompile skill): low effort + 2048-tok ThinkGuard + presence_penalty=1.0 + 16K cap.")}
            }
        };
    }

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
    if (isQwen4()) {
        if (m_cfg.qwen4VramLayers != 0 || !m_cfg.qwen4Ple
            || m_cfg.qwen4Mtp != 1 || m_cfg.qwen4MtpVocab != 98304
            || !m_cfg.qwen4Dflash2 || m_cfg.qwen4Dflash2Mode != "nvfp4" || m_cfg.qwen4Dflash2Vocab != 98304
            || !m_cfg.qwen4Lookup)
            return "custom";
        if (m_cfg.ctx == 131072 && !m_cfg.qwen4Basin && m_cfg.qwen4Mode == "nvfp4"
            && m_cfg.qwen4Kv == "q4" && m_cfg.qwen4Effort == "high")
            return "qwen4_daily";
        if (m_cfg.ctx == 131072 && !m_cfg.qwen4Basin && m_cfg.qwen4Mode == "nvfp4"
            && m_cfg.qwen4Kv == "q4" && m_cfg.qwen4Effort == "off")
            return "qwen4_instant";
        if (m_cfg.ctx == 65536 && !m_cfg.qwen4Basin && m_cfg.qwen4Mode == "fp8"
            && m_cfg.qwen4Kv == "bf16" && m_cfg.qwen4Effort == "high")
            return "qwen4_quality";
        if (m_cfg.ctx == 262144 && m_cfg.qwen4Basin && m_cfg.qwen4Mode == "nvfp4"
            && m_cfg.qwen4Kv == "q4" && m_cfg.qwen4Effort == "high")
            return "qwen4_ultralong";
        if (m_cfg.ctx == 131072 && !m_cfg.qwen4Basin && m_cfg.qwen4Mode == "nvfp4"
            && m_cfg.qwen4Kv == "q4" && m_cfg.qwen4Effort == "low")
            return "qwen4_decompile";
        return "custom";
    }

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
    if (id == "qwen4" || id == "qwen4-35b-a3b")
        return m_modelsDir + "/qwen4-35b-a3b-squid";
    if (id == "qwen4-obliterated" || id == "qwen4-35b-a3b-obliterated")
        return m_modelsDir + "/qwen4-35b-a3b-obliterated-squid";
    if (id == "inkblot")
        return m_modelsDir + "/inkblot-2-mini-uncensored-squid";
    if (id == "caveling")
        return m_modelsDir + "/caveling-2-mini-uncensored-squid";
    if (id == "caveling-hermes")
        return m_modelsDir + "/caveling-2-mini-hermes-squid";
    if (id == "hermes")
        return m_modelsDir + "/inkling-2-mini-hermes-squid";
    if (id == "base")
        return m_modelsDir + "/inkling-2-mini-uncensored-squid";
    if (id == "official")
        return m_modelsDir + "/inkling-2-mini-official";
    return id;
}

bool Backend::currentModelHasUncensor() const {
    for (const QVariant &v : m_models) {
        const QVariantMap m = v.toMap();
        if (m.value("id").toString() == m_cfg.model)
            return m.value("hasUncensor").toBool();
    }
    if (!m_remoteHost.isEmpty())
        return false;
    return QFileInfo::exists(resolvedModelPath(m_cfg.model) + "/uncensor.safetensors");
}

QStringList Backend::sshArgs(const QString &remoteCmd) const {
    return {
        "-o", "BatchMode=yes",
        "-o", "ConnectTimeout=4",
        "-o", "ServerAliveInterval=10",
        "-o", "ServerAliveCountMax=2",
        "-o", "ControlMaster=auto",
        "-o", "ControlPersist=120",
        "-o", "ControlPath=/tmp/squidctl-ssh-%C",
        m_remoteHost,
        remoteCmd
    };
}

bool Backend::runRemoteSync(const QString &remoteCmd, QByteArray *stdoutOut,
                            QByteArray *stderrOut, const QByteArray &stdinData,
                            int timeoutMs) const {
    QProcess proc;
    proc.start("ssh", sshArgs(remoteCmd));
    if (!proc.waitForStarted(4000)) {
        if (stderrOut)
            *stderrOut = proc.errorString().toUtf8();
        return false;
    }
    if (!stdinData.isEmpty())
        proc.write(stdinData);
    proc.closeWriteChannel();
    if (!proc.waitForFinished(timeoutMs)) {
        proc.kill();
        proc.waitForFinished(500);
        if (stderrOut)
            *stderrOut = "SSH command timed out";
        return false;
    }
    if (stdoutOut)
        *stdoutOut = proc.readAllStandardOutput();
    if (stderrOut)
        *stderrOut = proc.readAllStandardError();
    return proc.exitStatus() == QProcess::NormalExit && proc.exitCode() == 0;
}

void Backend::refreshModels() {
    struct KnownModel {
        const char *id;
        const char *dirName;
        const char *label;
        const char *source;
        const char *description;
        const char *engine;
    };
    const KnownModel known[] = {
        {"qwen4", "qwen4-35b-a3b-squid", "Qwen4-35B-A3B", "Qwen/Qwen4-35B-A3B (RadixArk NVFP4)",
         "35B-A3B hybrid GDN(30L)+QSA(10L)+NVMe PLE · 142–196 tok/s w/ DFlash 2 BlockVer · 1.2–1.3K FP8 prefill · 12.1 s load", "squid-qwen4"},
        {"qwen4-obliterated", "qwen4-35b-a3b-obliterated-squid", "Qwen4-35B-A3B Uncensored (DealignAI)", "dealignai/Qwen4-35B-A3B-UNCENSORED-NVFP4",
         "Hessian-calibrated GPTQ-NVFP4 · #1 community uncensored · 90.0% MMLU-570 · 97.9% HB-240 · official T=1.0, p=0.95, k=20", "squid-qwen4"},
        {"inkblot", "inkblot-2-mini-uncensored-squid", "Inkblot-2-Mini", "Ex0bit/Inkblot-2-mini",
         "327 BF16/FP32 loop-control/attn/router edits · 6/7 kv_problem_bench · 45% fewer thinking tokens", "squid5090"},
        {"caveling", "caveling-2-mini-uncensored-squid", "Caveling-2-Mini", "caveman-so/caveling-2-mini",
         "168 BF16 attention projection edits · ~43% fewer reasoning tokens", "squid5090"},
        {"caveling-hermes", "caveling-2-mini-hermes-squid", "Caveling-2-Mini + Hermes LoRA", "caveman-so + AtomicChat Hermes LoRA",
         "Caveling-2-Mini with AtomicChat Hermes Agent Q/K/V/O coding LoRA baked in (scale 0.5)", "squid5090"},
        {"hermes", "inkling-2-mini-hermes-squid", "Inkling-2-Mini + Hermes LoRA", "thinkingmachines + AtomicChat Hermes LoRA",
         "Inkling-2-Mini with AtomicChat Hermes Agent Q/K/V/O coding LoRA baked in (scale 0.5 · 34% fewer output tokens)", "squid5090"},
        {"base", "inkling-2-mini-uncensored-squid", "Inkling-2-Mini Uncensored", "thinkingmachines + AtomicChat",
         "Base Inkling-2-Mini checkpoint with AtomicChat rank-1 uncensor LoRA", "squid5090"},
        {"official", "inkling-2-mini-official", "Inkling-2-Mini Official", "thinkingmachines/Inkling-2-Mini",
         "Unmodified official checkpoint without uncensor projection", "squid5090"}
    };

    QVariantList modelList;
    QSet<QString> seenDirs;
    QVariantList priorList;
    priorList.append(QVariantMap{
        {"id", "auto"},
        {"label", tr("Auto (match model)")},
        {"path", ""}
    });

    if (!m_remoteHost.isEmpty()) {
        struct RemoteDir {
            bool hasConfig = false;
            bool hasUncensor = false;
            bool isQwen4 = false;
        };
        QMap<QString, RemoteDir> remoteDirs;
        QList<QPair<QString, QString>> remotePriors;

        QString script = QString(
            "M=%1; R=%2; Q=%3; "
            "if [ -d \"$M\" ]; then "
            "  for d in \"$M\"/*/; do "
            "    [ -d \"$d\" ] || continue; "
            "    n=$(basename \"$d\"); "
            "    c=0; [ -e \"$d/config.json\" ] && c=1; "
            "    u=0; [ -e \"$d/uncensor.safetensors\" ] && u=1; "
            "    q=0; [ -e \"$d/qwen4-model.safetensors\" ] && q=1; "
            "    printf 'DIR\\t%s\\t%s\\t%s\\t%s\\n' \"$n\" \"$c\" \"$u\" \"$q\"; "
            "  done; "
            "fi; "
            "for pdir in \"$M\" \"$R\" \"$Q\"; do "
            "  [ -n \"$pdir\" ] && [ -d \"$pdir\" ] || continue; "
            "  for f in \"$pdir\"/*.bin; do "
            "    [ -f \"$f\" ] || continue; "
            "    printf 'PRIOR\\t%s\\t%s\\n' \"$f\" \"$(basename \"$f\")\"; "
            "  done; "
            "done"
        ).arg(shSingleQuote(m_modelsDir), shSingleQuote(m_repoPriorsDir), shSingleQuote(m_qwen4PriorsDir));

        QByteArray out, err;
        if (runRemoteSync(script, &out, &err)) {
            const auto lines = QString::fromUtf8(out).split('\n', Qt::SkipEmptyParts);
            for (const QString &line : lines) {
                const auto cols = line.split('\t');
                if (cols.size() == 5 && cols[0] == "DIR") {
                    remoteDirs.insert(cols[1], RemoteDir{cols[2] == "1", cols[3] == "1", cols[4] == "1"});
                } else if (cols.size() == 3 && cols[0] == "PRIOR") {
                    remotePriors.append({cols[1], cols[2]});
                }
            }
        } else {
            setStatus(tr("Cannot reach %1 over SSH: %2").arg(m_remoteHost, QString::fromUtf8(err).trimmed()), true);
        }

        for (const auto &k : known) {
            const QString dirName = QString::fromLatin1(k.dirName);
            if (!remoteDirs.contains(dirName))
                continue;
            seenDirs.insert(dirName);
            const QString full = m_modelsDir + "/" + dirName;
            modelList.append(QVariantMap{
                {"id", QString::fromUtf8(k.id)},
                {"label", QString::fromUtf8(k.label)},
                {"source", QString::fromUtf8(k.source)},
                {"description", QString::fromUtf8(k.description)},
                {"path", full},
                {"engine", QString::fromUtf8(k.engine)},
                {"hasUncensor", remoteDirs.value(dirName).hasUncensor}
            });
        }

        for (auto it = remoteDirs.cbegin(); it != remoteDirs.cend(); ++it) {
            if (seenDirs.contains(it.key()) || (!it.value().hasConfig && !it.value().isQwen4))
                continue;
            const QString full = m_modelsDir + "/" + it.key();
            modelList.append(QVariantMap{
                {"id", full},
                {"label", it.key()},
                {"source", tr("Remote checkpoint (%1)").arg(m_remoteHost)},
                {"description", full},
                {"path", full},
                {"engine", it.value().isQwen4 ? "squid-qwen4" : "squid5090"},
                {"hasUncensor", it.value().hasUncensor}
            });
        }

        QSet<QString> seenBins;
        for (const auto &p : remotePriors) {
            if (seenBins.contains(p.second))
                continue;
            seenBins.insert(p.second);
            priorList.append(QVariantMap{
                {"id", p.first},
                {"label", p.second},
                {"path", p.first}
            });
        }
    } else {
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
                {"engine", QString::fromUtf8(k.engine)},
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
                // Skip raw unpacked HF source dir when packed squid dir exists.
                if (fi.fileName().endsWith("-hf"))
                    continue;
                const bool isQ4 = QFileInfo::exists(fi.absoluteFilePath() + "/qwen4-model.safetensors");
                const bool hasCfg = QFileInfo::exists(fi.absoluteFilePath() + "/config.json");
                if (!hasCfg && !isQ4)
                    continue;
                modelList.append(QVariantMap{
                    {"id", fi.absoluteFilePath()},
                    {"label", fi.fileName()},
                    {"source", tr("Local checkpoint")},
                    {"description", fi.absoluteFilePath()},
                    {"path", fi.absoluteFilePath()},
                    {"engine", isQ4 ? "squid-qwen4" : "squid5090"},
                    {"hasUncensor", QFileInfo::exists(fi.absoluteFilePath() + "/uncensor.safetensors")}
                });
            }
        }

        QSet<QString> seenBins;
        QStringList priorDirs{m_modelsDir};
        if (!m_repoPriorsDir.isEmpty()) priorDirs << m_repoPriorsDir;
        if (!m_qwen4PriorsDir.isEmpty()) priorDirs << m_qwen4PriorsDir;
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
    }

    // Always ensure at least the default inkblot entry is listed even if modelsDir is empty.
    if (modelList.isEmpty()) {
        modelList.append(QVariantMap{
            {"id", "inkblot"},
            {"label", "Inkblot-2-Mini"},
            {"source", "Ex0bit/Inkblot-2-mini"},
            {"description", tr("Checkpoint directory not found in %1").arg(m_modelsDir)},
            {"path", resolvedModelPath("inkblot")},
            {"engine", "squid5090"},
            {"hasUncensor", false}
        });
    }

    m_models = modelList;
    m_priors = priorList;
    emit modelsChanged();
    emit configChanged();
}

void Backend::loadFromDisk() {
    if (!m_remoteHost.isEmpty()) {
        QByteArray out, err;
        const QString cmd = QString("if [ -f %1 ]; then cat %1; fi").arg(shSingleQuote(m_configPath));
        if (runRemoteSync(cmd, &out, &err)) {
            m_cfg = parseEnv(QString::fromUtf8(out));
        } else {
            m_cfg = SquidConfig{};
        }
        m_saved = m_cfg;
        emit configChanged();
        return;
    }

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
    lines << QString(": \"${QWEN4_MODE:=%1}\"").arg(shellQuoteValue(cfg.qwen4Mode));
    lines << QString(": \"${QWEN4_KV:=%1}\"").arg(shellQuoteValue(cfg.qwen4Kv));
    lines << QString(": \"${QWEN4_EFFORT:=%1}\"").arg(shellQuoteValue(cfg.qwen4Effort));
    lines << QString(": \"${QWEN4_BASIN:=%1}\"").arg(cfg.qwen4Basin ? "1" : "0");
    lines << QString(": \"${QWEN4_VRAM_LAYERS:=%1}\"").arg(cfg.qwen4VramLayers);
    lines << QString(": \"${QWEN4_PLE:=%1}\"").arg(cfg.qwen4Ple ? "1" : "0");
    lines << QString(": \"${QWEN4_MTP:=%1}\"").arg(cfg.qwen4Mtp);
    lines << QString(": \"${QWEN4_MTP_VOCAB:=%1}\"").arg(cfg.qwen4MtpVocab);
    lines << QString(": \"${QWEN4_DFLASH2:=%1}\"").arg(cfg.qwen4Dflash2 ? "1" : "0");
    lines << QString(": \"${QWEN4_DFLASH2_MODE:=%1}\"").arg(shellQuoteValue(cfg.qwen4Dflash2Mode));
    lines << QString(": \"${QWEN4_DFLASH2_VOCAB:=%1}\"").arg(cfg.qwen4Dflash2Vocab);
    lines << QString(": \"${QWEN4_LOOKUP:=%1}\"").arg(cfg.qwen4Lookup ? "1" : "0");
    lines << QString(": \"${QWEN4_PREFIX_RAM_MB:=%1}\"").arg(cfg.qwen4PrefixRamMb);
    if (!cfg.qwen4PrefixDir.isEmpty())
        lines << QString(": \"${QWEN4_PREFIX_DIR:=%1}\"").arg(shellQuoteValue(cfg.qwen4PrefixDir));
    lines << QString(": \"${QWEN4_TEMP:=%1}\"").arg(QString::number(cfg.qwen4Temp, 'f', 2));
    lines << QString(": \"${QWEN4_TOP_P:=%1}\"").arg(QString::number(cfg.qwen4TopP, 'f', 2));
    lines << QString(": \"${QWEN4_MIN_P:=%1}\"").arg(QString::number(cfg.qwen4MinP, 'f', 2));
    lines << QString(": \"${QWEN4_TOP_K:=%1}\"").arg(cfg.qwen4TopK);
    lines << QString(": \"${QWEN4_PRESENCE_PENALTY:=%1}\"").arg(QString::number(cfg.qwen4PresencePenalty, 'f', 2));
    if (cfg.qwen4MaxThinkTokens != 0)
        lines << QString(": \"${QWEN4_MAX_THINK_TOKENS:=%1}\"").arg(cfg.qwen4MaxThinkTokens);
    lines << QString(": \"${QWEN4_LOOP4HC:=%1}\"").arg(cfg.qwen4Loop4hc ? "1" : "0");
    lines << QString(": \"${QWEN4_LOOP4HC_PASSES:=%1}\"").arg(cfg.qwen4Loop4hcPasses);
    lines << QString(": \"${QWEN4_LOOP4HC_SPLIT:=%1}\"").arg(cfg.qwen4Loop4hcSplit ? "1" : "0");
    lines << QString(": \"${QWEN4_LOOP4HC_CD:=%1}\"").arg(QString::number(cfg.qwen4Loop4hcCd, 'f', 2));
    lines << QString(": \"${QWEN4_LOOP4HC_MTP_ADAPTER:=%1}\"").arg(cfg.qwen4Loop4hcMtpAdapter ? "1" : "0");
    lines << QString(": \"${QWEN4_PREFILL_FP8:=%1}\"").arg(cfg.qwen4PrefillFp8 ? "1" : "0");
    lines << QString(": \"${QWEN4_MOE_SPEC_BUDGET:=%1}\"").arg(cfg.qwen4MoeSpecBudget);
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
        else if (key == "QWEN4_MODE" && (val == "nvfp4" || val == "fp8" || val == "exact")) cfg.qwen4Mode = val;
        else if (key == "QWEN4_KV" && (val == "q4" || val == "fp8" || val == "bf16")) cfg.qwen4Kv = val;
        else if (key == "QWEN4_EFFORT" && (val == "xhigh" || val == "high" || val == "low" || val == "off")) cfg.qwen4Effort = val;
        else if (key == "QWEN4_BASIN") cfg.qwen4Basin = (val != "0");
        else if (key == "QWEN4_VRAM_LAYERS") { int n = val.toInt(&ok); if (ok && n >= 0 && n <= 40) cfg.qwen4VramLayers = n; }
        else if (key == "QWEN4_PLE") cfg.qwen4Ple = (val != "0");
        else if (key == "QWEN4_MTP") { int n = val.toInt(&ok); if (ok && n >= 0 && n <= 7) cfg.qwen4Mtp = n; }
        else if (key == "QWEN4_MTP_VOCAB") { int n = val.toInt(&ok); if (ok && n >= 0 && n <= 248320) cfg.qwen4MtpVocab = n; }
        else if (key == "QWEN4_DFLASH2") cfg.qwen4Dflash2 = (val != "0");
        else if (key == "QWEN4_DFLASH2_MODE" && (val == "nvfp4" || val == "fp8" || val == "exact")) cfg.qwen4Dflash2Mode = val;
        else if (key == "QWEN4_DFLASH2_VOCAB") { int n = val.toInt(&ok); if (ok && n >= 0 && n <= 248320) cfg.qwen4Dflash2Vocab = n; }
        else if (key == "QWEN4_LOOKUP") cfg.qwen4Lookup = (val != "0");
        else if (key == "QWEN4_PREFIX_RAM_MB") { int n = val.toInt(&ok); if (ok && n >= 0 && n <= 65536) cfg.qwen4PrefixRamMb = n; }
        else if (key == "QWEN4_PREFIX_DIR") cfg.qwen4PrefixDir = val;
        else if (key == "QWEN4_TEMP") { double d = val.toDouble(&ok); if (ok && d >= 0.0 && d <= 2.0) cfg.qwen4Temp = d; }
        else if (key == "QWEN4_TOP_P") { double d = val.toDouble(&ok); if (ok && d >= 0.05 && d <= 1.0) cfg.qwen4TopP = d; }
        else if (key == "QWEN4_MIN_P") { double d = val.toDouble(&ok); if (ok && d >= 0.0 && d <= 1.0) cfg.qwen4MinP = d; }
        else if (key == "QWEN4_TOP_K") { int n = val.toInt(&ok); if (ok && n >= 0 && n <= 200) cfg.qwen4TopK = n; }
        else if (key == "QWEN4_PRESENCE_PENALTY") { double d = val.toDouble(&ok); if (ok && d >= 0.0 && d <= 3.0) cfg.qwen4PresencePenalty = d; }
        else if (key == "QWEN4_MAX_THINK_TOKENS") { int n = val.toInt(&ok); if (ok && n >= -1 && n <= 65536) cfg.qwen4MaxThinkTokens = n; }
        else if (key == "QWEN4_LOOP4HC") cfg.qwen4Loop4hc = (val != "0");
        else if (key == "QWEN4_LOOP4HC_PASSES") { int n = val.toInt(&ok); if (ok && n >= 2 && n <= 3) cfg.qwen4Loop4hcPasses = n; }
        else if (key == "QWEN4_LOOP4HC_SPLIT") cfg.qwen4Loop4hcSplit = (val != "0");
        else if (key == "QWEN4_LOOP4HC_CD") { double d = val.toDouble(&ok); if (ok && d >= 0.0 && d <= 1.0) cfg.qwen4Loop4hcCd = d; }
        else if (key == "QWEN4_LOOP4HC_MTP_ADAPTER") cfg.qwen4Loop4hcMtpAdapter = (val != "0");
        else if (key == "QWEN4_PREFILL_FP8") cfg.qwen4PrefillFp8 = (val != "0");
        else if (key == "QWEN4_MOE_SPEC_BUDGET") { int n = val.toInt(&ok); if (ok && n >= 0 && n <= 64) cfg.qwen4MoeSpecBudget = n; }
    }
    return cfg;
}

QString Backend::commandPreview() const {
    QStringList env;
    env << QString("MODEL=%1").arg(m_cfg.model);
    if (isQwen4()) {
        if (!m_cfg.prior.isEmpty() && m_cfg.prior != "auto")
            env << QString("PRIOR=%1").arg(m_cfg.prior);
        env << QString("CTX=%1").arg(m_cfg.ctx);
        if (m_cfg.maxOut != 16384)
            env << QString("MAX_OUT=%1").arg(m_cfg.maxOut);
        env << QString("QWEN4_MODE=%1").arg(m_cfg.qwen4Mode);
        env << QString("QWEN4_KV=%1").arg(m_cfg.qwen4Kv);
        env << QString("QWEN4_EFFORT=%1").arg(m_cfg.qwen4Effort);
        if (m_cfg.qwen4Basin)
            env << "QWEN4_BASIN=1";
        if (m_cfg.qwen4VramLayers != 0)
            env << QString("QWEN4_VRAM_LAYERS=%1").arg(m_cfg.qwen4VramLayers);
        if (!m_cfg.qwen4Ple)
            env << "QWEN4_PLE=0";
        if (m_cfg.qwen4Mtp != 1)
            env << QString("QWEN4_MTP=%1").arg(m_cfg.qwen4Mtp);
        if (m_cfg.qwen4Mtp > 0 && m_cfg.qwen4MtpVocab != 98304)
            env << QString("QWEN4_MTP_VOCAB=%1").arg(m_cfg.qwen4MtpVocab);
        if (!m_cfg.qwen4Dflash2)
            env << "QWEN4_DFLASH2=0";
        if (m_cfg.qwen4Dflash2 && m_cfg.qwen4Dflash2Mode != "nvfp4")
            env << QString("QWEN4_DFLASH2_MODE=%1").arg(m_cfg.qwen4Dflash2Mode);
        if (m_cfg.qwen4Dflash2 && m_cfg.qwen4Dflash2Vocab != 98304)
            env << QString("QWEN4_DFLASH2_VOCAB=%1").arg(m_cfg.qwen4Dflash2Vocab);
        if (!m_cfg.qwen4Lookup)
            env << "QWEN4_LOOKUP=0";
        if (m_cfg.qwen4PrefixRamMb != 2048)
            env << QString("QWEN4_PREFIX_RAM_MB=%1").arg(m_cfg.qwen4PrefixRamMb);
        if (!m_cfg.qwen4PrefixDir.isEmpty())
            env << QString("QWEN4_PREFIX_DIR=%1").arg(m_cfg.qwen4PrefixDir);
        if (!almostEqual(m_cfg.qwen4Temp, 1.0))
            env << QString("QWEN4_TEMP=%1").arg(QString::number(m_cfg.qwen4Temp, 'f', 2));
        if (!almostEqual(m_cfg.qwen4TopP, 0.95))
            env << QString("QWEN4_TOP_P=%1").arg(QString::number(m_cfg.qwen4TopP, 'f', 2));
        if (!almostEqual(m_cfg.qwen4MinP, 0.0))
            env << QString("QWEN4_MIN_P=%1").arg(QString::number(m_cfg.qwen4MinP, 'f', 2));
        if (m_cfg.qwen4TopK != 20)
            env << QString("QWEN4_TOP_K=%1").arg(m_cfg.qwen4TopK);
        if (!almostEqual(m_cfg.qwen4PresencePenalty, 1.0))
            env << QString("QWEN4_PRESENCE_PENALTY=%1").arg(QString::number(m_cfg.qwen4PresencePenalty, 'f', 2));
        if (m_cfg.qwen4MaxThinkTokens != 0)
            env << QString("QWEN4_MAX_THINK_TOKENS=%1").arg(m_cfg.qwen4MaxThinkTokens);
        if (m_cfg.qwen4Loop4hc) {
            env << "QWEN4_LOOP4HC=1";
            env << QString("QWEN4_LOOP4HC_PASSES=%1").arg(m_cfg.qwen4Loop4hcPasses);
            env << QString("QWEN4_LOOP4HC_SPLIT=%1").arg(m_cfg.qwen4Loop4hcSplit ? "1" : "0");
            if (!almostEqual(m_cfg.qwen4Loop4hcCd, 0.0))
                env << QString("QWEN4_LOOP4HC_CD=%1").arg(QString::number(m_cfg.qwen4Loop4hcCd, 'f', 2));
            if (!m_cfg.qwen4Loop4hcMtpAdapter)
                env << "QWEN4_LOOP4HC_MTP_ADAPTER=0";
        }
        if (!m_cfg.qwen4PrefillFp8)
            env << "QWEN4_PREFILL_FP8=0";
        if (m_cfg.qwen4MoeSpecBudget > 0)
            env << QString("QWEN4_MOE_SPEC_BUDGET=%1").arg(m_cfg.qwen4MoeSpecBudget);
        if (!m_cfg.vision)
            env << "SQUID_VISION=0";
        if (m_cfg.vision && m_cfg.imageMaxTokens != 1600)
            env << QString("SQUID_IMAGE_MAX_TOKENS=%1").arg(m_cfg.imageMaxTokens);
        if (m_cfg.port != 8080)
            env << QString("PORT=%1").arg(m_cfg.port);
        const QString cmd = env.join(' ') + " ~/Work/models/run-squid.sh";
        if (!m_remoteHost.isEmpty())
            return QString("ssh %1 %2").arg(m_remoteHost, shSingleQuote(cmd));
        return cmd;
    }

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

    const QString cmd = env.join(' ') + " ~/Work/models/run-squid.sh";
    if (!m_remoteHost.isEmpty())
        return QString("ssh %1 %2").arg(m_remoteHost, shSingleQuote(cmd));
    return cmd;
}

void Backend::applyPreset(const QString &presetId) {
    // Switching a recommendation preset keeps the chosen model, uncensor, prior, and port intact.
    if (presetId == "qwen4_daily") {
        m_cfg.ctx = 131072;
        m_cfg.qwen4Mode = "nvfp4";
        m_cfg.qwen4Kv = "q4";
        m_cfg.qwen4Effort = "high";
        m_cfg.qwen4Basin = false;
        m_cfg.qwen4VramLayers = 0;
        m_cfg.qwen4Ple = true;
        m_cfg.qwen4Mtp = 1;
        m_cfg.qwen4MtpVocab = 98304;
        m_cfg.qwen4Dflash2 = true;
        m_cfg.qwen4Dflash2Mode = "nvfp4";
        m_cfg.qwen4Dflash2Vocab = 98304;
        m_cfg.qwen4Lookup = true;
        m_cfg.qwen4Temp = 1.00; m_cfg.qwen4TopP = 0.95; m_cfg.qwen4MinP = 0.00; m_cfg.qwen4TopK = 20;
        m_cfg.qwen4PresencePenalty = 1.00; m_cfg.qwen4MaxThinkTokens = 0;
    } else if (presetId == "qwen4_instant") {
        m_cfg.ctx = 131072;
        m_cfg.qwen4Mode = "nvfp4";
        m_cfg.qwen4Kv = "q4";
        m_cfg.qwen4Effort = "off";
        m_cfg.qwen4Basin = false;
        m_cfg.qwen4VramLayers = 0;
        m_cfg.qwen4Ple = true;
        m_cfg.qwen4Mtp = 1;
        m_cfg.qwen4MtpVocab = 98304;
        m_cfg.qwen4Dflash2 = true;
        m_cfg.qwen4Dflash2Mode = "nvfp4";
        m_cfg.qwen4Dflash2Vocab = 98304;
        m_cfg.qwen4Lookup = true;
        m_cfg.qwen4Temp = 1.00; m_cfg.qwen4TopP = 0.95; m_cfg.qwen4MinP = 0.00; m_cfg.qwen4TopK = 20;
        m_cfg.qwen4PresencePenalty = 1.00; m_cfg.qwen4MaxThinkTokens = 0;
    } else if (presetId == "qwen4_quality") {
        m_cfg.ctx = 65536;
        m_cfg.qwen4Mode = "fp8";
        m_cfg.qwen4Kv = "bf16";
        m_cfg.qwen4Effort = "high";
        m_cfg.qwen4Basin = false;
        m_cfg.qwen4VramLayers = 0;
        m_cfg.qwen4Ple = true;
        m_cfg.qwen4Mtp = 1;
        m_cfg.qwen4MtpVocab = 98304;
        m_cfg.qwen4Dflash2 = true;
        m_cfg.qwen4Dflash2Mode = "nvfp4";
        m_cfg.qwen4Dflash2Vocab = 98304;
        m_cfg.qwen4Lookup = true;
        m_cfg.qwen4Temp = 1.00; m_cfg.qwen4TopP = 0.95; m_cfg.qwen4MinP = 0.00; m_cfg.qwen4TopK = 20;
        m_cfg.qwen4PresencePenalty = 1.00; m_cfg.qwen4MaxThinkTokens = 0;
    } else if (presetId == "qwen4_ultralong") {
        m_cfg.ctx = 262144;
        m_cfg.qwen4Mode = "nvfp4";
        m_cfg.qwen4Kv = "q4";
        m_cfg.qwen4Effort = "high";
        m_cfg.qwen4Basin = true;
        m_cfg.qwen4VramLayers = 0;
        m_cfg.qwen4Ple = true;
        m_cfg.qwen4Mtp = 1;
        m_cfg.qwen4MtpVocab = 98304;
        m_cfg.qwen4Dflash2 = true;
        m_cfg.qwen4Dflash2Mode = "nvfp4";
        m_cfg.qwen4Dflash2Vocab = 98304;
        m_cfg.qwen4Lookup = true;
        m_cfg.qwen4Temp = 1.00; m_cfg.qwen4TopP = 0.95; m_cfg.qwen4MinP = 0.00; m_cfg.qwen4TopK = 20;
        m_cfg.qwen4PresencePenalty = 1.00; m_cfg.qwen4MaxThinkTokens = 0;
    } else if (presetId == "qwen4_decompile") {
        m_cfg.ctx = 131072;
        m_cfg.maxOut = 16384;
        m_cfg.qwen4Mode = "nvfp4";
        m_cfg.qwen4Kv = "q4";
        m_cfg.qwen4Effort = "low";
        m_cfg.qwen4Basin = false;
        m_cfg.qwen4VramLayers = 0;
        m_cfg.qwen4Ple = true;
        m_cfg.qwen4Mtp = 1;
        m_cfg.qwen4MtpVocab = 98304;
        m_cfg.qwen4Dflash2 = true;
        m_cfg.qwen4Dflash2Mode = "nvfp4";
        m_cfg.qwen4Dflash2Vocab = 98304;
        m_cfg.qwen4Lookup = true;
        m_cfg.qwen4Temp = 1.00; m_cfg.qwen4TopP = 0.95; m_cfg.qwen4MinP = 0.00; m_cfg.qwen4TopK = 20;
        m_cfg.qwen4PresencePenalty = 1.00; m_cfg.qwen4MaxThinkTokens = 2048;
    } else if (presetId == "daily") {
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
    if (isQwen4()) {
        const QString curModel = m_cfg.model;
        m_cfg = SquidConfig{};
        m_cfg.model = curModel;
        m_cfg.maxOut = 16384;
        if (curModel == "qwen4-obliterated" || curModel == "qwen4-35b-a3b-obliterated") {
            emit configChanged();
            setStatus(tr("Reset to Daily Driver defaults (Qwen4-35B-A3B Uncensored · DealignAI)"));
            return;
        }
        emit configChanged();
        setStatus(tr("Reset to Daily Driver defaults (Qwen4-35B-A3B)"));
        return;
    }
    m_cfg = SquidConfig{};
    emit configChanged();
    setStatus(tr("Reset to Daily Driver defaults (Inkblot-2-Mini)"));
}

bool Backend::save() {
    const QByteArray payload = serializeEnv(m_cfg).toUtf8();
    if (!m_remoteHost.isEmpty()) {
        const QString qCfg = shSingleQuote(m_configPath);
        const QString cmd = QString(
            "CFG=%1; mkdir -p \"$(dirname \"$CFG\")\" && tmp=$(mktemp \"$CFG.tmp.XXXXXX\") && cat > \"$tmp\" && mv -f \"$tmp\" \"$CFG\""
        ).arg(qCfg);
        QByteArray err;
        if (!runRemoteSync(cmd, nullptr, &err, payload)) {
            setStatus(tr("Failed to save to %1:%2: %3").arg(m_remoteHost, m_configPath, QString::fromUtf8(err).trimmed()), true);
            return false;
        }
        m_saved = m_cfg;
        emit configChanged();
        setStatus(tr("Saved configuration to %1:%2").arg(m_remoteHost, m_configPath));
        return true;
    }

    const QFileInfo fi(m_configPath);
    QDir().mkpath(fi.absolutePath());

    // Write atomically via QSaveFile so run-squid.sh never reads a truncated env file.
    QSaveFile file(m_configPath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        setStatus(tr("Could not write %1: %2").arg(m_configPath, file.errorString()), true);
        return false;
    }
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
    if (m_remoteHost.isEmpty() && !QFileInfo::exists(m_ensureScript)) {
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
    setStatus(tr("Stopping model server..."));

    if (!m_remoteHost.isEmpty()) {
        m_actionKind = ActionKind::Stop;
        const QString cmd =
            "pkill -x 'squid5090|squid-qwen4' || true; "
            "for i in $(seq 1 40); do pgrep -x 'squid5090|squid-qwen4' >/dev/null 2>&1 || exit 0; sleep 0.25; done; "
            "echo 'Engine did not exit within 10 seconds' >&2; exit 1";
        m_actionProc.start("ssh", sshArgs(cmd));
        return;
    }

    QProcess::execute("pkill", {"-x", "squid5090|squid-qwen4"});
    m_stopWaitTicks = 0;
    m_stopWaitTimer.start();
}

void Backend::applyAndRestart() {
    if (m_actionRunning)
        return;
    if (!save())
        return;
    if (m_remoteHost.isEmpty() && !QFileInfo::exists(m_ensureScript)) {
        setStatus(tr("Saved config, but launcher script not found: %1").arg(m_ensureScript), true);
        return;
    }

    const QString engName = isQwen4() ? "squid-qwen4" : "squid5090";
    m_actionRunning = true;
    if (!m_remoteHost.isEmpty()) {
        m_actionKind = ActionKind::Restart;
        m_serverState = m_processAlive ? "stopping" : "starting";
        emit serverChanged();
        setStatus(tr("Restarting %1 on %2 (~20 s load)...").arg(engName, m_remoteHost));
        const QString cmd = QString(
            "if pgrep -x 'squid5090|squid-qwen4' >/dev/null 2>&1; then "
            "  pkill -x 'squid5090|squid-qwen4' || true; "
            "  for i in $(seq 1 40); do pgrep -x 'squid5090|squid-qwen4' >/dev/null 2>&1 || break; sleep 0.25; done; "
            "  if pgrep -x 'squid5090|squid-qwen4' >/dev/null 2>&1; then "
            "    echo 'Engine did not exit within 10 seconds' >&2; exit 1; "
            "  fi; "
            "fi; "
            "SQUID_TOOL=lan SQUID_PORT=%1 %2 __ensure"
        ).arg(m_cfg.port).arg(shSingleQuote(m_ensureScript));
        m_actionProc.start("ssh", sshArgs(cmd));
        return;
    }

    const bool runningNow = (QProcess::execute("pgrep", {"-x", "squid5090|squid-qwen4"}) == 0);
    if (runningNow) {
        m_restartAfterStop = true;
        m_serverState = "stopping";
        emit serverChanged();
        setStatus(tr("Restarting %1 with new settings...").arg(engName));
        QProcess::execute("pkill", {"-x", "squid5090|squid-qwen4"});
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
    const QString engName = isQwen4() ? "squid-qwen4" : "squid5090";
    if (!m_remoteHost.isEmpty()) {
        m_actionKind = ActionKind::Start;
        setStatus(tr("Starting %1 on %2 (~20 s load)...").arg(engName, m_remoteHost));
        const QString cmd = QString("SQUID_TOOL=lan SQUID_PORT=%1 %2 __ensure")
            .arg(m_cfg.port).arg(shSingleQuote(m_ensureScript));
        m_actionProc.start("ssh", sshArgs(cmd));
        return;
    }
    setStatus(tr("Starting %1 (~20 s load)...").arg(engName));

    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert("SQUID_TOOL", "lan");
    env.insert("SQUID_PORT", QString::number(m_cfg.port));
    m_actionProc.setProcessEnvironment(env);
    m_actionKind = ActionKind::Start;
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
    if (!m_remoteHost.isEmpty()) {
        if (m_pgrepProc.state() == QProcess::NotRunning) {
            const QString cmd = QString(
                "alive=0; pgrep -x 'squid5090|squid-qwen4' >/dev/null 2>&1 && alive=1; "
                "healthy=0; [ \"$alive\" = 1 ] && curl -sf -m 1 http://127.0.0.1:%1/v1/models >/dev/null 2>&1 && healthy=1; "
                "printf 'ALIVE=%s\\nHEALTHY=%s\\n---SQUIDCTL-HEAD---\\n' \"$alive\" \"$healthy\"; "
                "[ -f %2 ] && head -c 8192 %2 || true; "
                "printf '\\n---SQUIDCTL-TAIL---\\n'; "
                "[ -f %2 ] && tail -c 16384 %2 || true"
            ).arg(m_cfg.port).arg(shSingleQuote(m_logPath));
            m_pgrepProc.start("ssh", sshArgs(cmd));
        }
        return;
    }
    if (m_pgrepProc.state() == QProcess::NotRunning)
        m_pgrepProc.start("pgrep", {"-x", "squid5090|squid-qwen4"});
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

    applyLogAndTelemetry(headText, text);
}

void Backend::applyLogAndTelemetry(const QString &headText, const QString &text) {
    const QString telemetrySource = headText + "\n" + text;

    // Extract concise runtime telemetry from the latest startup lines (supports both squid5090 & squid-qwen4).
    QStringList parts;
    static const QRegularExpression q4InitRe(R"(\[engine\] Qwen4 initialized max_ctx=(\d+)\s*\|\s*kv=([^|]+?)\s*\|.*free VRAM=(\d+ MiB))");
    static const QRegularExpression q4ModeRe(R"(\[weights\] Qwen4-35B-A3B loaded mode=(\S+))");
    static const QRegularExpression q4MtpRe(R"(\[weights\] Qwen4-35B-A3B loaded .*\|\s*MTP=(\S+))");
    static const QRegularExpression q4Df2Re(R"(\[dflash2\] Loaded block-8 draft mode=(\S+))");
    static const QRegularExpression q4CacheRe(R"(\[dcache\] Qwen4 decode cache:\s*(\d+) host experts cached)");
    static const QRegularExpression q4PrefixRe(R"(\[prefix-store\] Enabled:.*RAM cap=(\d+) MiB\s*\|\s*disk=(\S+))");
    static const QRegularExpression q4VisOnRe(R"(\[vision\] Qwen4 vision on:\s*up to (\d+) tokens/image)");
    static const QRegularExpression q4VisOffRe(R"(\[vision\] disabled by SQUID_VISION=0)");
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

    if (auto q4m = lastMatch(q4InitRe); q4m.hasMatch()) {
        parts << "Qwen4-35B-A3B";
        parts << QString("%1K ctx").arg(q4m.captured(1).toInt() / 1024);
        parts << QString("kv=%1").arg(q4m.captured(2).trimmed());
        if (auto mm = lastMatch(q4ModeRe); mm.hasMatch())
            parts << QString("mode=%1").arg(mm.captured(1));
        if (auto cm = lastMatch(q4CacheRe); cm.hasMatch())
            parts << QString("%1 cached").arg(cm.captured(1));
        if (auto df2m = lastMatch(q4Df2Re); df2m.hasMatch())
            parts << QString("DFlash2(%1)").arg(df2m.captured(1));
        else if (auto mtpm = lastMatch(q4MtpRe); mtpm.hasMatch() && mtpm.captured(1) != "off")
            parts << QString("MTP=%1").arg(mtpm.captured(1));
        if (auto pm = lastMatch(q4PrefixRe); pm.hasMatch()) {
            const QString disk = pm.captured(2);
            parts << (disk == "off"
                ? QString("prefix=%1M").arg(pm.captured(1))
                : QString("prefix=%1M+disk").arg(pm.captured(1)));
        }
        if (auto vm = lastMatch(q4VisOnRe); vm.hasMatch())
            parts << QString("vision≤%1").arg(vm.captured(1));
        else if (lastMatch(q4VisOffRe).hasMatch())
            parts << "vision=off";
        parts << QString("%1 free").arg(q4m.captured(3));
    } else {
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
    }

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
    const bool toQwen4 = (v == "qwen4" || v == "qwen4-35b-a3b"
        || v == "qwen4-obliterated" || v == "qwen4-35b-a3b-obliterated");
    const bool atLegacyOblitSampling =
        (almostEqual(m_cfg.qwen4Temp, 0.70) && almostEqual(m_cfg.qwen4TopP, 0.95)
         && almostEqual(m_cfg.qwen4MinP, 0.08) && m_cfg.qwen4TopK == 0)
        || (almostEqual(m_cfg.qwen4Temp, 0.70) && almostEqual(m_cfg.qwen4TopP, 0.80)
            && almostEqual(m_cfg.qwen4MinP, 0.00) && m_cfg.qwen4TopK == 20);
    m_cfg.model = v;
    if (toQwen4 && atLegacyOblitSampling) {
        m_cfg.qwen4Temp = 1.00; m_cfg.qwen4TopP = 0.95; m_cfg.qwen4MinP = 0.00; m_cfg.qwen4TopK = 20;
    }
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
    v = qBound(4096, v, isQwen4() ? 1048576 : 262144);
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
void Backend::setQwen4Mode(const QString &v) {
    if (m_cfg.qwen4Mode == v) return;
    m_cfg.qwen4Mode = v;
    emit configChanged();
}
void Backend::setQwen4Kv(const QString &v) {
    if (m_cfg.qwen4Kv == v) return;
    m_cfg.qwen4Kv = v;
    emit configChanged();
}
void Backend::setQwen4Effort(const QString &v) {
    if (m_cfg.qwen4Effort == v) return;
    m_cfg.qwen4Effort = v;
    emit configChanged();
}
void Backend::setQwen4Basin(bool v) {
    if (m_cfg.qwen4Basin == v) return;
    m_cfg.qwen4Basin = v;
    emit configChanged();
}
void Backend::setQwen4VramLayers(int v) {
    v = qBound(0, v, 12);
    if (m_cfg.qwen4VramLayers == v) return;
    m_cfg.qwen4VramLayers = v;
    emit configChanged();
}
void Backend::setQwen4Ple(bool v) {
    if (m_cfg.qwen4Ple == v) return;
    m_cfg.qwen4Ple = v;
    emit configChanged();
}
void Backend::setQwen4Mtp(int v) {
    v = qBound(0, v, 7);
    if (m_cfg.qwen4Mtp == v) return;
    m_cfg.qwen4Mtp = v;
    emit configChanged();
}
void Backend::setQwen4MtpVocab(int v) {
    v = qBound(0, v, 248320);
    if (m_cfg.qwen4MtpVocab == v) return;
    m_cfg.qwen4MtpVocab = v;
    emit configChanged();
}
void Backend::setQwen4Dflash2(bool v) {
    if (m_cfg.qwen4Dflash2 == v) return;
    m_cfg.qwen4Dflash2 = v;
    emit configChanged();
}
void Backend::setQwen4Dflash2Mode(const QString &v) {
    if (v != "nvfp4" && v != "fp8" && v != "exact") return;
    if (m_cfg.qwen4Dflash2Mode == v) return;
    m_cfg.qwen4Dflash2Mode = v;
    emit configChanged();
}
void Backend::setQwen4Dflash2Vocab(int v) {
    v = qBound(0, v, 248320);
    if (m_cfg.qwen4Dflash2Vocab == v) return;
    m_cfg.qwen4Dflash2Vocab = v;
    emit configChanged();
}
void Backend::setQwen4Lookup(bool v) {
    if (m_cfg.qwen4Lookup == v) return;
    m_cfg.qwen4Lookup = v;
    emit configChanged();
}
void Backend::setQwen4PrefixRamMb(int v) {
    v = qBound(0, v, 65536);
    if (m_cfg.qwen4PrefixRamMb == v) return;
    m_cfg.qwen4PrefixRamMb = v;
    emit configChanged();
}
void Backend::setQwen4PrefixDir(const QString &v) {
    const QString trimmed = v.trimmed();
    if (m_cfg.qwen4PrefixDir == trimmed) return;
    m_cfg.qwen4PrefixDir = trimmed;
    emit configChanged();
}
void Backend::setQwen4Temp(double v) {
    v = qBound(0.0, v, 2.0);
    if (almostEqual(m_cfg.qwen4Temp, v)) return;
    m_cfg.qwen4Temp = v;
    emit configChanged();
}
void Backend::setQwen4TopP(double v) {
    v = qBound(0.05, v, 1.0);
    if (almostEqual(m_cfg.qwen4TopP, v)) return;
    m_cfg.qwen4TopP = v;
    emit configChanged();
}
void Backend::setQwen4MinP(double v) {
    v = qBound(0.0, v, 1.0);
    if (almostEqual(m_cfg.qwen4MinP, v)) return;
    m_cfg.qwen4MinP = v;
    emit configChanged();
}
void Backend::setQwen4TopK(int v) {
    v = qBound(0, v, 200);
    if (m_cfg.qwen4TopK == v) return;
    m_cfg.qwen4TopK = v;
    emit configChanged();
}
void Backend::setQwen4PresencePenalty(double v) {
    v = qBound(0.0, v, 3.0);
    if (almostEqual(m_cfg.qwen4PresencePenalty, v)) return;
    m_cfg.qwen4PresencePenalty = v;
    emit configChanged();
}
void Backend::setQwen4MaxThinkTokens(int v) {
    v = qBound(-1, v, 65536);
    if (m_cfg.qwen4MaxThinkTokens == v) return;
    m_cfg.qwen4MaxThinkTokens = v;
    emit configChanged();
}
void Backend::setQwen4Loop4hc(bool v) {
    if (m_cfg.qwen4Loop4hc == v) return;
    m_cfg.qwen4Loop4hc = v;
    emit configChanged();
}
void Backend::setQwen4Loop4hcPasses(int v) {
    v = qBound(2, v, 3);
    if (m_cfg.qwen4Loop4hcPasses == v) return;
    m_cfg.qwen4Loop4hcPasses = v;
    emit configChanged();
}
void Backend::setQwen4Loop4hcSplit(bool v) {
    if (m_cfg.qwen4Loop4hcSplit == v) return;
    m_cfg.qwen4Loop4hcSplit = v;
    emit configChanged();
}
void Backend::setQwen4Loop4hcCd(double v) {
    v = qBound(0.0, v, 1.0);
    if (almostEqual(m_cfg.qwen4Loop4hcCd, v)) return;
    m_cfg.qwen4Loop4hcCd = v;
    emit configChanged();
}
void Backend::setQwen4Loop4hcMtpAdapter(bool v) {
    if (m_cfg.qwen4Loop4hcMtpAdapter == v) return;
    m_cfg.qwen4Loop4hcMtpAdapter = v;
    emit configChanged();
}
void Backend::setQwen4PrefillFp8(bool v) {
    if (m_cfg.qwen4PrefillFp8 == v) return;
    m_cfg.qwen4PrefillFp8 = v;
    emit configChanged();
}
void Backend::setQwen4MoeSpecBudget(int v) {
    v = qBound(0, v, 64);
    if (m_cfg.qwen4MoeSpecBudget == v) return;
    m_cfg.qwen4MoeSpecBudget = v;
    emit configChanged();
}
