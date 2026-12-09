#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QtTest>

#include "backend.h"
#include "theme.h"
#include "translator.h"

class SquidCtlTests : public QObject {
    Q_OBJECT

private slots:
    void defaultsMatchDailyDriverInkblot()
    {
        QTemporaryDir dir;
        Backend backend(dir.filePath("env"), dir.path(), dir.filePath("squid.log"), {}, false);

        QCOMPARE(backend.model(), QString("inkblot"));
        QCOMPARE(backend.activePreset(), QString("daily"));
        QCOMPARE(backend.ctx(), 131072);
        QCOMPARE(backend.maxOut(), 65536);
        QCOMPARE(backend.basin(), true);
        QCOMPARE(backend.localKv(), QString("wht_q4"));
        QCOMPARE(backend.effectiveN2(), 96);
        QCOMPARE(backend.fast(), true);
        QCOMPARE(backend.mtp(), 7);
        QCOMPARE(backend.demote(), 300);
        QCOMPARE(backend.prefixCacheRamMb(), 4096);
        QCOMPARE(backend.prefixCacheDiskMb(), 16384);
        QCOMPARE(backend.httpRecvTimeoutS(), 10);
        QCOMPARE(backend.httpSendTimeoutS(), 30);
        QCOMPARE(backend.dirty(), false);
    }

    void presetSwitchingAndCustomDetection()
    {
        QTemporaryDir dir;
        Backend backend(dir.filePath("env"), dir.path(), dir.filePath("squid.log"), {}, false);
        backend.setModel("caveling");

        backend.applyPreset("long_session");
        QCOMPARE(backend.model(), QString("caveling")); // Model stays intact across preset switch.
        QCOMPARE(backend.activePreset(), QString("long_session"));
        QCOMPARE(backend.ctx(), 262144);
        QCOMPARE(backend.basin(), true);
        QCOMPARE(backend.effectiveN2(), 80);

        backend.applyPreset("dense");
        QCOMPARE(backend.activePreset(), QString("dense"));
        QCOMPARE(backend.basin(), false);
        QCOMPARE(backend.kv(), QString("wht_q4"));
        QCOMPARE(backend.effectiveN2(), 0);

        backend.applyPreset("zero_loss");
        QCOMPARE(backend.activePreset(), QString("zero_loss"));
        QCOMPARE(backend.basin(), true);
        QCOMPARE(backend.localKv(), QString("bf16"));
        QCOMPARE(backend.effectiveN2(), 64);

        // Tweaking a variable drops into custom.
        backend.setN2Value(110);
        QCOMPARE(backend.activePreset(), QString("custom"));
    }

    void saveAndReloadRoundTrip()
    {
        QTemporaryDir dir;
        const QString envPath = dir.filePath("config/env");

        {
            Backend backend(envPath, dir.path(), dir.filePath("squid.log"), {}, false);
            backend.setModel("caveling");
            backend.setUncensor(false);
            backend.setMaxOut(32768);
            backend.applyPreset("long_session");
            backend.setBasinResident(3000); // rounds up to multiple of 256 -> 3072 (matches basin_kv.zig)
            backend.setBasinCap(6);
            backend.setBasinAlpha(0.35);
            backend.setBasinCofetch(false);
            backend.setDsparkRing(8192);
            backend.setDraftVocab("full");
            backend.setPrefixStore(false);
            backend.setPrefixCacheRamMb(2048);
            backend.setPrefixCacheDiskMb(8192);
            backend.setVision(false);
            backend.setImageMaxTokens(1024);
            backend.setHttpRecvTimeoutS(25);
            backend.setHttpSendTimeoutS(60);
            backend.setPort(8090);
            QVERIFY(backend.dirty());
            QVERIFY(backend.save());
            QVERIFY(!backend.dirty());
        }

        Backend reloaded(envPath, dir.path(), dir.filePath("squid.log"), {}, false);
        QCOMPARE(reloaded.model(), QString("caveling"));
        QCOMPARE(reloaded.uncensor(), false);
        QCOMPARE(reloaded.ctx(), 262144);
        QCOMPARE(reloaded.maxOut(), 32768);
        QCOMPARE(reloaded.basin(), true);
        QCOMPARE(reloaded.n2Auto(), false);
        QCOMPARE(reloaded.n2Value(), 80);
        QCOMPARE(reloaded.basinResident(), 3072);
        QCOMPARE(reloaded.basinCap(), 6);
        QVERIFY(qAbs(reloaded.basinAlpha() - 0.35) < 0.001);
        QCOMPARE(reloaded.basinCofetch(), false);
        QCOMPARE(reloaded.dsparkRing(), 8192);
        QCOMPARE(reloaded.draftVocab(), QString("full"));
        QCOMPARE(reloaded.prefixStore(), false);
        QCOMPARE(reloaded.prefixCacheRamMb(), 2048);
        QCOMPARE(reloaded.prefixCacheDiskMb(), 8192);
        QCOMPARE(reloaded.vision(), false);
        QCOMPARE(reloaded.imageMaxTokens(), 1024);
        QCOMPARE(reloaded.httpRecvTimeoutS(), 25);
        QCOMPARE(reloaded.httpSendTimeoutS(), 60);
        QCOMPARE(reloaded.port(), 8090);
        QVERIFY(reloaded.commandPreview().contains("MAX_OUT=32768"));
        QVERIFY(reloaded.commandPreview().contains("SQUID_HTTP_RECV_TIMEOUT_S=25"));
        QVERIFY(reloaded.commandPreview().contains("SQUID_HTTP_SEND_TIMEOUT_S=60"));
        QVERIFY(!reloaded.dirty());
    }

    void discoversLocalCheckpointsAndPriors()
    {
        QTemporaryDir dir;
        QDir root(dir.path());
        root.mkpath("inkblot-2-mini-uncensored-squid");
        write(dir.filePath("inkblot-2-mini-uncensored-squid/uncensor.safetensors"), "x");
        root.mkpath("custom-test-model");
        write(dir.filePath("custom-test-model/config.json"), "{}");
        write(dir.filePath("inkblot-2-mini-routing-prior.bin"), "prior");

        root.mkpath("inkling-2-mini-hermes-squid");
        write(dir.filePath("inkling-2-mini-hermes-squid/uncensor.safetensors"), "x");
        root.mkpath("caveling-2-mini-hermes-squid");
        write(dir.filePath("caveling-2-mini-hermes-squid/uncensor.safetensors"), "x");

        Backend backend(dir.filePath("env"), dir.path(), dir.filePath("squid.log"), {}, false);
        QCOMPARE(backend.models().size(), 4);
        QVERIFY(backend.currentModelHasUncensor());
        backend.setModel("hermes");
        QVERIFY(backend.currentModelHasUncensor());
        QVERIFY(backend.commandPreview().contains("MODEL=hermes"));
        backend.setModel("caveling-hermes");
        QVERIFY(backend.currentModelHasUncensor());
        QVERIFY(backend.commandPreview().contains("MODEL=caveling-hermes"));
        QCOMPARE(backend.priors().size(), 2); // auto + inkblot-2-mini-routing-prior.bin
    }

    void qwen4SelectionPresetsAndRoundTrip()
    {
        QTemporaryDir dir;
        QDir root(dir.path());
        root.mkpath("qwen4-35b-a3b-squid");
        write(dir.filePath("qwen4-35b-a3b-squid/qwen4-model.safetensors"), "q4");
        root.mkpath("qwen4-35b-a3b-obliterated-squid");
        write(dir.filePath("qwen4-35b-a3b-obliterated-squid/qwen4-model.safetensors"), "q4o");
        write(dir.filePath("qwen4-35b-a3b-routing-prior.bin"), "prior");
        const QString envPath = dir.filePath("config/env");

        {
            Backend backend(envPath, dir.path(), dir.filePath("squid.log"), {}, false);
            backend.setModel("qwen4");
            QVERIFY(backend.isQwen4());
            QCOMPARE(backend.presets().size(), 5);
            QCOMPARE(backend.presets().first().toMap().value("id").toString(), QString("qwen4_daily"));
            QCOMPARE(backend.activePreset(), QString("qwen4_daily"));

            backend.applyPreset("qwen4_decompile");
            QCOMPARE(backend.activePreset(), QString("qwen4_decompile"));
            QCOMPARE(backend.qwen4Effort(), QString("low"));
            QCOMPARE(backend.maxOut(), 16384);
            QVERIFY(qAbs(backend.qwen4PresencePenalty() - 1.0) < 0.001);
            QCOMPARE(backend.qwen4MaxThinkTokens(), 2048);

            backend.applyPreset("qwen4_instant");
            QCOMPARE(backend.activePreset(), QString("qwen4_instant"));
            QCOMPARE(backend.qwen4Effort(), QString("off"));

            backend.applyPreset("qwen4_quality");
            QCOMPARE(backend.activePreset(), QString("qwen4_quality"));
            QCOMPARE(backend.ctx(), 65536);
            QCOMPARE(backend.qwen4Mode(), QString("fp8"));
            QCOMPARE(backend.qwen4Kv(), QString("bf16"));

            backend.applyPreset("qwen4_ultralong");
            QCOMPARE(backend.activePreset(), QString("qwen4_ultralong"));
            QCOMPARE(backend.ctx(), 262144);
            QCOMPARE(backend.qwen4Basin(), true);

            backend.setQwen4VramLayers(10);
            backend.setQwen4Ple(false);
            backend.setQwen4Mtp(2);
            backend.setQwen4MtpVocab(131072);
            backend.setQwen4Dflash2(false);
            backend.setQwen4Dflash2Mode("fp8");
            backend.setQwen4Dflash2Vocab(248320);
            backend.setQwen4Lookup(false);
            backend.setQwen4PrefixRamMb(4096);
            backend.setQwen4PrefixDir("/tmp/q4-prefix-test");
            backend.setQwen4Temp(0.7);
            backend.setQwen4TopP(0.95);
            backend.setQwen4MinP(0.08);
            backend.setQwen4TopK(0);
            backend.setImageMaxTokens(1024);
            QCOMPARE(backend.activePreset(), QString("custom"));
            QVERIFY(backend.commandPreview().contains("MODEL=qwen4"));
            QVERIFY(backend.commandPreview().contains("QWEN4_BASIN=1"));
            QVERIFY(backend.commandPreview().contains("QWEN4_VRAM_LAYERS=10"));
            QVERIFY(backend.commandPreview().contains("QWEN4_PLE=0"));
            QVERIFY(backend.commandPreview().contains("QWEN4_MTP=2"));
            QVERIFY(backend.commandPreview().contains("QWEN4_MTP_VOCAB=131072"));
            QVERIFY(backend.commandPreview().contains("QWEN4_DFLASH2=0"));
            QVERIFY(backend.commandPreview().contains("QWEN4_LOOKUP=0"));
            QVERIFY(backend.commandPreview().contains("QWEN4_PREFIX_RAM_MB=4096"));
            QVERIFY(backend.commandPreview().contains("QWEN4_PREFIX_DIR=/tmp/q4-prefix-test"));
            QVERIFY(backend.commandPreview().contains("QWEN4_MIN_P=0.08"));
            QVERIFY(backend.commandPreview().contains("QWEN4_TOP_K=0"));
            QVERIFY(backend.commandPreview().contains("SQUID_IMAGE_MAX_TOKENS=1024"));
            backend.setVision(false);
            QVERIFY(backend.commandPreview().contains("SQUID_VISION=0"));
            QVERIFY(!backend.commandPreview().contains("SQUID_IMAGE_MAX_TOKENS="));
            backend.setVision(true);
            backend.setModel("qwen4-obliterated");
            QVERIFY(backend.isQwen4());
            QVERIFY(backend.commandPreview().contains("MODEL=qwen4-obliterated"));
            // Switching onto DealignAI resets legacy OBLITERATUS sampling (0.70 / min_p=0.08) to official Qwen4 sampling
            QVERIFY(qAbs(backend.qwen4Temp() - 1.0) < 0.001);
            QVERIFY(qAbs(backend.qwen4MinP() - 0.0) < 0.001);
            QCOMPARE(backend.qwen4TopK(), 20);
            // Re-apply custom sampling to test env round-trip
            backend.setQwen4Temp(0.7);
            backend.setQwen4TopP(0.95);
            backend.setQwen4MinP(0.08);
            backend.setQwen4TopK(0);
            QVERIFY(backend.save());
        }

        Backend reloaded(envPath, dir.path(), dir.filePath("squid.log"), {}, false);
        QCOMPARE(reloaded.model(), QString("qwen4-obliterated"));
        QVERIFY(reloaded.isQwen4());
        QCOMPARE(reloaded.ctx(), 262144);
        QCOMPARE(reloaded.qwen4Basin(), true);
        QCOMPARE(reloaded.qwen4VramLayers(), 10);
        QCOMPARE(reloaded.qwen4Ple(), false);
        QCOMPARE(reloaded.qwen4Mtp(), 2);
        QCOMPARE(reloaded.qwen4MtpVocab(), 131072);
        QCOMPARE(reloaded.qwen4Dflash2(), false);
        QCOMPARE(reloaded.qwen4Dflash2Mode(), QString("fp8"));
        QCOMPARE(reloaded.qwen4Dflash2Vocab(), 248320);
        QCOMPARE(reloaded.qwen4Lookup(), false);
        QCOMPARE(reloaded.qwen4PrefixRamMb(), 4096);
        QCOMPARE(reloaded.qwen4PrefixDir(), QString("/tmp/q4-prefix-test"));
        QCOMPARE(reloaded.vision(), true);
        QCOMPARE(reloaded.imageMaxTokens(), 1024);
        QVERIFY(qAbs(reloaded.qwen4Temp() - 0.7) < 0.001);
        QVERIFY(qAbs(reloaded.qwen4TopP() - 0.95) < 0.001);
        QVERIFY(qAbs(reloaded.qwen4MinP() - 0.08) < 0.001);
        QCOMPARE(reloaded.qwen4TopK(), 0);
        QVERIFY(!reloaded.dirty());

        // Verify DealignAI Uncensored Recommendation presets use official Qwen4 sampling
        QVERIFY(reloaded.presets().first().toMap().value("name").toString().contains("DealignAI"));
        reloaded.applyPreset("qwen4_instant");
        QVERIFY(qAbs(reloaded.qwen4Temp() - 1.0) < 0.001);
        QVERIFY(qAbs(reloaded.qwen4TopP() - 0.95) < 0.001);
        QVERIFY(qAbs(reloaded.qwen4MinP() - 0.0) < 0.001);
        QCOMPARE(reloaded.qwen4TopK(), 20);
        reloaded.applyPreset("qwen4_daily");
        QCOMPARE(reloaded.qwen4Mtp(), 1);
        QCOMPARE(reloaded.qwen4MtpVocab(), 98304);
        QCOMPARE(reloaded.qwen4Dflash2(), true);
        QCOMPARE(reloaded.qwen4Dflash2Mode(), QString("nvfp4"));
        QCOMPARE(reloaded.qwen4Dflash2Vocab(), 98304);
        QCOMPARE(reloaded.qwen4Lookup(), true);
        QVERIFY(qAbs(reloaded.qwen4Temp() - 1.0) < 0.001);
        QVERIFY(qAbs(reloaded.qwen4TopP() - 0.95) < 0.001);
        QVERIFY(qAbs(reloaded.qwen4MinP() - 0.0) < 0.001);
        QCOMPARE(reloaded.qwen4TopK(), 20);
        reloaded.setModel("qwen4");
        QVERIFY(qAbs(reloaded.qwen4Temp() - 1.0) < 0.001);
        QVERIFY(qAbs(reloaded.qwen4MinP() - 0.0) < 0.001);
        QCOMPARE(reloaded.qwen4TopK(), 20);
    }

    void parsesQwen4LiveTelemetryWithMtpAndPrefixStore()
    {
        QTemporaryDir dir;
        const QString logPath = dir.filePath("squid.log");
        write(logPath,
              "[weights] Qwen4-35B-A3B loaded mode=nvfp4 in 19.20s (cache=hit) | VRAM=1.33 GiB | PLE=nvme-fp8 | MTP=on(host-moe)\n"
              "[dcache] Qwen4 decode cache: 3129 host experts cached (416 Bank-A + 2713 persistent Bank-B, prior=loaded)\n"
              "[vision] Qwen4 vision on: up to 1600 tokens/image\n"
              "[prefix-store] Enabled: up to 16 slots | RAM cap=2048 MiB | disk=off (0 warm slots)\n"
              "[engine] Qwen4 initialized max_ctx=131072 | kv=q4 | runtime VRAM=1.61 GiB | free VRAM=126 MiB / 7857 MiB\n");
        Backend backend(dir.filePath("env"), dir.path(), logPath, {}, false);
        backend.refreshStatus();
        QVERIFY(backend.runningSummary().contains("Qwen4-35B-A3B"));
        QVERIFY(backend.runningSummary().contains("128K ctx"));
        QVERIFY(backend.runningSummary().contains("3129 cached"));
        QVERIFY(backend.runningSummary().contains("MTP=on(host-moe)"));
        QVERIFY(backend.runningSummary().contains("prefix=2048M"));
        QVERIFY(backend.runningSummary().contains("vision≤1600"));
        QVERIFY(backend.runningSummary().contains("126 MiB free"));
    }

    void themeFallsBackAndReadsAccent()
    {
        QTemporaryDir dir;
        Theme fallback(dir.path());
        QCOMPARE(fallback.accent(), QString("#FFD60A"));
        QCOMPARE(fallback.accentForeground(), QString("black"));

        QDir(dir.path()).mkpath("theme");
        write(dir.filePath("theme/colors.toml"), "accent = \"#112233\"\n");
        Theme themed(dir.path());
        QCOMPARE(themed.accent(), QString("#112233"));
        QCOMPARE(themed.accentForeground(), QString("white"));
    }

    void themeFollowsHyprlandRounding()
    {
        QTemporaryDir dir;
        const QString response = dir.filePath("response.json");
        const QString command = dir.filePath("hyprctl");
        write(command, "#!/bin/sh\ncat '" + response.toUtf8() + "'\n");
        QVERIFY(QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        write(response, "{\"int\":0}");

        Theme theme(dir.path(), nullptr, command);
        QCOMPARE(theme.radius(), 0);
        write(response, "{\"int\":8}");
        QTRY_COMPARE(theme.radius(), 8);
    }

    void translatorFollowsLanguageFile()
    {
        QTemporaryDir dir;
        write(dir.filePath("language"), "da\n");
        write(dir.filePath("da.json"), R"({"Save": "Gem"})");

        Translator translator(dir.filePath("language"), dir.path());
        QCOMPARE(translator.language(), QString("da"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Gem"));
        QVERIFY(translator.translate("Main", "Unknown").isNull());
    }

    void qwen4PiLoraRoundTripsEnv()
    {
        SquidConfig cfg;
        cfg.model = "qwen4";
        cfg.qwen4PiLora = true;
        const QString serialized = Backend::serializeEnv(cfg);
        QVERIFY(serialized.contains("QWEN4_PI_LORA:=1"));
        const SquidConfig parsed = Backend::parseEnv(serialized);
        QVERIFY(parsed.qwen4PiLora);

        cfg.qwen4PiLora = false;
        const SquidConfig parsedOff = Backend::parseEnv(Backend::serializeEnv(cfg));
        QVERIFY(!parsedOff.qwen4PiLora);
    }

    void addonDetectionDrafterAndWarnings()
    {
        QTemporaryDir dir;
        QDir root(dir.path());
        root.mkpath("qwen4-35b-a3b-squid");
        write(dir.filePath("qwen4-35b-a3b-squid/qwen4-model.safetensors"), "q4");
        // Add-on folders (including one with config.json) must NOT appear as standalone checkpoints.
        root.mkpath("qwen4-35b-a3b-dflash2");
        write(dir.filePath("qwen4-35b-a3b-dflash2/config.json"), "{}");
        write(dir.filePath("qwen4-35b-a3b-dflash2/model.safetensors"), "df2");
        root.mkpath("loop4hc");
        write(dir.filePath("loop4hc/loop4hc_v30_qwen4_35b_zero_lora_fp32.safetensors"), "l4");
        write(dir.filePath("loop4hc/loop4hc_mtp_adapter.safetensors"), "mtp");
        root.mkpath("qwen4-pi-lora");
        write(dir.filePath("qwen4-pi-lora/adapter_model.safetensors"), "pi");

        Backend backend(dir.filePath("env"), dir.path(), dir.filePath("squid.log"), {}, false);
        QCOMPARE(backend.models().size(), 1);
        QVERIFY(backend.hasDflash2());
        QVERIFY(backend.hasLoop4hc());
        QVERIFY(backend.hasLoop4hcMtpAdapter());
        QVERIFY(backend.hasPiLora());

        backend.setModel("qwen4");
        QCOMPARE(backend.effectiveQwen4Drafter(), QString("dflash2"));

        // Enabling Loop4-HC overrides DFlash 2 -> effective drafter becomes MTP, with an info notice.
        backend.setQwen4Loop4hc(true);
        QCOMPARE(backend.effectiveQwen4Drafter(), QString("mtp"));
        QVERIFY(!backend.configWarnings().isEmpty());

        // Switching drafter to off disables drafting cleanly.
        backend.selectQwen4Drafter("off");
        QCOMPARE(backend.effectiveQwen4Drafter(), QString("off"));
        QCOMPARE(backend.qwen4Dflash2(), false);
        QCOMPARE(backend.qwen4Mtp(), 0);

        // Selecting DFlash 2 turns Loop4-HC off and restores DFlash 2.
        backend.selectQwen4Drafter("dflash2");
        QCOMPARE(backend.qwen4Loop4hc(), false);
        QCOMPARE(backend.effectiveQwen4Drafter(), QString("dflash2"));

        // >128K without BasinQSA produces a warning with a one-click fix.
        backend.setCtx(262144);
        backend.setQwen4Basin(false);
        bool sawBasinWarn = false;
        for (const QVariant &w : backend.configWarnings()) {
            if (w.toMap().value("fixId").toString() == "enable_qwen4_basin")
                sawBasinWarn = true;
        }
        QVERIFY(sawBasinWarn);
        backend.applyQuickFix("enable_qwen4_basin");
        QVERIFY(backend.qwen4Basin());

        // Squid5090 warnings + quick fixes.
        backend.setModel("inkblot");
        backend.setBasin(false);
        backend.setCtx(262144);
        backend.setLocalKv("q4");
        QVERIFY(backend.configWarnings().size() >= 2);
        backend.applyQuickFix("enable_basin");
        backend.applyQuickFix("local_kv_wht_q4");
        QVERIFY(backend.basin());
        QCOMPARE(backend.localKv(), QString("wht_q4"));
    }

    void groupsVariantsIntoModelFamiliesAndRemembersChoice()
    {
        QTemporaryDir dir;
        QDir root(dir.path());
        root.mkpath("qwen4-35b-a3b-squid");
        write(dir.filePath("qwen4-35b-a3b-squid/qwen4-model.safetensors"), "q4");
        root.mkpath("qwen4-35b-a3b-obliterated-squid");
        write(dir.filePath("qwen4-35b-a3b-obliterated-squid/qwen4-model.safetensors"), "q4o");
        root.mkpath("inkblot-2-mini-uncensored-squid");
        root.mkpath("caveling-2-mini-uncensored-squid");
        root.mkpath("inkling-2-mini-official");

        Backend backend(dir.filePath("env"), dir.path(), dir.filePath("squid.log"), {}, false);
        QCOMPARE(backend.modelFamilies().size(), 2);
        QCOMPARE(backend.modelFamilies().at(0).toMap().value("id").toString(), QString("qwen4"));
        QCOMPARE(backend.modelFamilies().at(0).toMap().value("variants").toList().size(), 2);
        QCOMPARE(backend.modelFamilies().at(1).toMap().value("id").toString(), QString("inkling"));
        QCOMPARE(backend.modelFamilies().at(1).toMap().value("variants").toList().size(), 3);

        // Pick a non-default variant in Qwen4, switch to Inkling, then switch back to Qwen4.
        backend.setModel("qwen4-obliterated");
        QCOMPARE(backend.activeModelFamily(), QString("qwen4"));
        backend.selectModelFamily("inkling");
        QCOMPARE(backend.activeModelFamily(), QString("inkling"));
        QCOMPARE(backend.model(), QString("inkblot"));

        backend.setModel("caveling");
        backend.selectModelFamily("qwen4");
        QCOMPARE(backend.model(), QString("qwen4-obliterated"));

        backend.selectModelFamily("inkling");
        QCOMPARE(backend.model(), QString("caveling"));
    }

    void folderUrlConversionHandlesPathsAndSpaces()
    {
        QTemporaryDir dir;
        QDir root(dir.path());
        root.mkpath("ssd cache");
        const QString folderPath = dir.filePath("ssd cache");

        Backend backend(dir.filePath("env"), dir.path(), dir.filePath("squid.log"), {}, false);
        const QUrl u = backend.folderUrlForPath(folderPath);
        QVERIFY(u.isLocalFile());
        QCOMPARE(backend.localPathFromUrl(u), QDir::cleanPath(folderPath));

        // Non-existent path falls back to home directory.
        const QUrl fallback = backend.folderUrlForPath(dir.filePath("does-not-exist"));
        QCOMPARE(backend.localPathFromUrl(fallback), QDir::cleanPath(QDir::homePath()));
    }

    void vramFitEstimatesMatch8GbConstraints()
    {
        QTemporaryDir dir;
        QDir root(dir.path());
        root.mkpath("qwen4-35b-a3b-squid");
        write(dir.filePath("qwen4-35b-a3b-squid/qwen4-model.safetensors"), "q4");
        root.mkpath("qwen4-35b-a3b-dflash2");
        write(dir.filePath("qwen4-35b-a3b-dflash2/model.safetensors"), "df2");

        Backend backend(dir.filePath("env"), dir.path(), dir.filePath("squid.log"), {}, false);
        backend.setModel("qwen4");
        QCOMPARE(backend.vramFitLevel(), QString("ok"));

        // 256K without BasinQSA should flag OOM on 8 GB.
        backend.setCtx(262144);
        backend.setQwen4Basin(false);
        QCOMPARE(backend.vramFitLevel(), QString("oom"));

        // Enabling BasinQSA brings it back to comfortable fit.
        backend.setQwen4Basin(true);
        QCOMPARE(backend.vramFitLevel(), QString("ok"));

        // Exact BF16 weights + BF16 KV at 128K without BasinQSA -> OOM.
        backend.setCtx(131072);
        backend.setQwen4Basin(false);
        backend.setQwen4Mode("exact");
        backend.setQwen4Kv("bf16");
        QCOMPARE(backend.vramFitLevel(), QString("oom"));

        // Squid5090 256K without BasinKV -> OOM.
        backend.setModel("inkblot");
        backend.setCtx(262144);
        backend.setBasin(false);
        QCOMPARE(backend.vramFitLevel(), QString("oom"));
        backend.setBasin(true);
        QCOMPARE(backend.vramFitLevel(), QString("ok"));
    }

    void customUserPresetsPersistApplyAndDelete()
    {
        QTemporaryDir dir;
        QDir root(dir.path());
        root.mkpath("qwen4-35b-a3b-squid");
        write(dir.filePath("qwen4-35b-a3b-squid/qwen4-model.safetensors"), "q4");
        const QString envPath = dir.filePath("cfg/env");

        QString savedId;
        {
            Backend backend(envPath, dir.path(), dir.filePath("squid.log"), {}, false);
            backend.setModel("qwen4");
            backend.setQwen4Effort("low");
            backend.setQwen4PiLora(true);
            backend.setQwen4PrefixDir("/tmp/ssd-cache");
            QVERIFY(backend.saveUserPreset("My Pi Setup"));
            QCOMPARE(backend.userPresets().size(), 1);
            savedId = backend.userPresets().first().toMap().value("id").toString();
            QCOMPARE(backend.activePreset(), savedId);
        }

        // Reload in a fresh Backend instance and verify persistence + engine filtering + apply + delete.
        Backend reloaded(envPath, dir.path(), dir.filePath("squid.log"), {}, false);
        reloaded.setModel("inkblot");
        QCOMPARE(reloaded.userPresets().size(), 0); // Filtered out for squid5090 engine.

        reloaded.setModel("qwen4");
        QCOMPARE(reloaded.userPresets().size(), 1);
        reloaded.applyPreset("qwen4_daily");
        QCOMPARE(reloaded.qwen4Effort(), QString("high"));
        reloaded.applyPreset(savedId);
        QCOMPARE(reloaded.qwen4Effort(), QString("low"));
        QCOMPARE(reloaded.qwen4PiLora(), true);
        QCOMPARE(reloaded.qwen4PrefixDir(), QString("/tmp/ssd-cache"));

        QVERIFY(reloaded.deleteUserPreset(savedId));
        QCOMPARE(reloaded.userPresets().size(), 0);
    }

    void liveTelemetryAndColorizedLogHtml()
    {
        QTemporaryDir dir;
        const QString logPath = dir.filePath("squid.log");
        write(logPath,
              "[weights] Qwen4-35B-A3B loaded mode=nvfp4 in 12.1s | MTP=off\n"
              "[dflash2] Loaded block-8 draft mode=nvfp4\n"
              "[dcache] Qwen4 decode cache: 3095 host experts cached\n"
              "[engine] Qwen4 initialized max_ctx=131072 | kv=q4 | free VRAM=126 MiB / 7857 MiB\n"
              "Warning: sample warn line\n"
              "[req] prompt=42 (cached=0) gen=128 | prefill=90.0ms | decode=800.0ms (160.0 tok/s)\n");

        Backend backend(dir.filePath("env"), dir.path(), logPath, {}, false);
        backend.refreshStatus();
        QCOMPARE(backend.liveFreeVram(), QString("126 MiB"));
        QCOMPARE(backend.liveCachedExperts(), QString("3095 experts"));
        QCOMPARE(backend.liveLastDecodeTps(), QString("160.0 tok/s"));
        QVERIFY(backend.serverLogHtml().contains("#f5be67")); // Warning highlighted amber
        QVERIFY(backend.serverLogHtml().contains("#7ee0b4")); // [req] highlighted green
        QVERIFY(backend.serverLogHtml().contains("#8cc4ff")); // [engine] highlighted blue
    }

    void qwen4DoesNotLeakPrefixStoreAndEscapesBraces()
    {
        SquidConfig cfg;
        cfg.model = "qwen4";
        cfg.prefixStore = false;
        cfg.qwen4PrefixDir = "/tmp/cache{a}b space";
        const QString serialized = Backend::serializeEnv(cfg);
        QVERIFY(!serialized.contains("SQUID_PREFIX_STORE"));
        QVERIFY(serialized.contains("\\}"));

        const SquidConfig parsed = Backend::parseEnv(serialized);
        QCOMPARE(parsed.qwen4PrefixDir, QString("/tmp/cache{a}b space"));

        // Non-Qwen4 still emits SQUID_PREFIX_STORE.
        cfg.model = "inkblot";
        const QString s5 = Backend::serializeEnv(cfg);
        QVERIFY(s5.contains("export SQUID_PREFIX_STORE=\"${SQUID_PREFIX_STORE:-0}\""));
    }

    void qwen4AdvancedKnobsRoundTripAndVramLayers()
    {
        QTemporaryDir dir;
        QDir root(dir.path());
        root.mkpath("qwen4-35b-a3b-squid");
        write(dir.filePath("qwen4-35b-a3b-squid/qwen4-model.safetensors"), "q4");
        root.mkpath("qwen4-35b-a3b-dflash2");
        write(dir.filePath("qwen4-35b-a3b-dflash2/model.safetensors"), "df2");

        Backend backend(dir.filePath("env"), dir.path(), dir.filePath("squid.log"), {}, false);
        backend.setModel("qwen4");
        backend.setQwen4PrefixDir("/tmp/ssd cache");
        QVERIFY(backend.commandPreview().contains("QWEN4_PREFIX_DIR='/tmp/ssd cache'"));

        // Vision uses 0 MiB permanent VRAM so toggling it must not alter estimated VRAM fit.
        const QString fitVisOn = backend.vramFitDetail();
        backend.setVision(false);
        QCOMPARE(backend.vramFitDetail(), fitVisOn);
        backend.setVision(true);

        // Pinning VRAM layers above 12 works up to 40 and increases fixed VRAM estimate.
        backend.setQwen4VramLayers(20);
        QCOMPARE(backend.qwen4VramLayers(), 20);
        QCOMPARE(backend.vramFitLevel(), QString("oom"));
        backend.setQwen4VramLayers(0);

        backend.setQwen4Loop4hc(true);
        backend.setQwen4Loop4hcPasses(2);
        backend.setQwen4Loop4hcSplit(false);
        backend.setQwen4Loop4hcCd(0.15);
        backend.setQwen4Loop4hcMtpAdapter(false);
        backend.setQwen4PrefillFp8(false);
        backend.setQwen4MoeSpecBudget(12);
        backend.setQwen4PresencePenalty(1.25);
        backend.setQwen4MaxThinkTokens(4096);
        QCOMPARE(backend.activePreset(), QString("custom"));
        QVERIFY(backend.save());

        Backend reloaded(dir.filePath("env"), dir.path(), dir.filePath("squid.log"), {}, false);
        QVERIFY(reloaded.qwen4Loop4hc());
        QCOMPARE(reloaded.qwen4Loop4hcPasses(), 2);
        QCOMPARE(reloaded.qwen4Loop4hcSplit(), false);
        QVERIFY(qAbs(reloaded.qwen4Loop4hcCd() - 0.15) < 0.001);
        QCOMPARE(reloaded.qwen4Loop4hcMtpAdapter(), false);
        QCOMPARE(reloaded.qwen4PrefillFp8(), false);
        QCOMPARE(reloaded.qwen4MoeSpecBudget(), 12);
        QVERIFY(qAbs(reloaded.qwen4PresencePenalty() - 1.25) < 0.001);
        QCOMPARE(reloaded.qwen4MaxThinkTokens(), 4096);

        reloaded.resetDefaults();
        QCOMPARE(reloaded.qwen4Loop4hc(), false);
        QCOMPARE(reloaded.qwen4PrefillFp8(), true);
        QCOMPARE(reloaded.qwen4MoeSpecBudget(), 0);
        QCOMPARE(reloaded.qwen4MaxThinkTokens(), 0);
    }

private:
    static void write(const QString &path, const QByteArray &contents)
    {
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        QCOMPARE(file.write(contents), contents.size());
    }
};

QTEST_MAIN(SquidCtlTests)
#include "squidctl_tests.moc"
