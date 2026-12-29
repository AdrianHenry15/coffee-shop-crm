import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import ts from "typescript";

const catalog = path.join(
    process.cwd(), "app", "lib", "catalog"
);

let passed = 0;

function pass(message) {
    console.log(`PASS ${++passed}: ${message}`);
}

function loadModule(filename, delays = []) {
    const source = fs.readFileSync(
        path.join(catalog, filename), "utf8"
    );

    const compiled = ts.transpileModule(source, {
        compilerOptions: {
            target: ts.ScriptTarget.ES2022,
            module: ts.ModuleKind.CommonJS
        }
    });

    const testModule = { exports: {} };

    vm.runInNewContext(compiled.outputText, {
        module: testModule,
        exports: testModule.exports,
        setTimeout(callback, delay) {
            delays.push(delay);
            callback();
        }
    });

    return testModule.exports;
}

const success = {
    data: { id: "fixture" },
    error: null
};

const contention = {
    data: null,
    error: {
        code: "55P03",
        message: "Catalog image operation in progress."
    }
};

async function runSequence(sequence) {
    const delays = [];

    const { retryCatalogLock } = loadModule(
        "lock-retry.ts", delays
    );

    let attempts = 0;

    const result = await retryCatalogLock(async () => {
        assert.ok(attempts < sequence.length);
        return sequence[attempts++];
    });

    return { result, attempts, delays };
}

async function main() {
    const { isCatalogLockContention } = loadModule(
        "lock-retry.ts"
    );

    assert.equal(
        isCatalogLockContention(contention.error), true
    );

    pass("SQLSTATE 55P03 correctly recognized");

    for (const value of [
        null, undefined, "", 55, {}, { code: "40001" }
    ]) {
        assert.equal(isCatalogLockContention(value), false);
    }

    pass("Unrelated and malformed errors are not contention");

    let outcome = await runSequence([success]);

    assert.equal(outcome.result, success);
    assert.equal(outcome.attempts, 1);
    assert.deepEqual(outcome.delays, []);

    pass("Successful mutation executes exactly once");

    outcome = await runSequence([
        contention, success
    ]);

    assert.equal(outcome.result, success);
    assert.equal(outcome.attempts, 2);
    assert.deepEqual(outcome.delays, [50]);

    pass("Temporary contention recovers on second attempt");

    outcome = await runSequence([
        contention,
        contention,
        contention,
        contention,
        success
    ]);

    assert.equal(outcome.result, success);
    assert.equal(outcome.attempts, 5);
    assert.deepEqual(
        outcome.delays, [50, 100, 200, 400]
    );

    pass("Final permitted attempt can succeed");

    outcome = await runSequence(
        Array(5).fill(contention)
    );

    assert.equal(outcome.result, contention);
    assert.equal(outcome.attempts, 5);
    assert.deepEqual(
        outcome.delays, [50, 100, 200, 400]
    );

    pass("Persistent contention stops after five attempts");

    assert.equal(
        outcome.delays.reduce((a, b) => a + b, 0),
        750
    );

    pass("Total scheduled backoff is exactly 750ms");

    const permanentErrors = [
        ["40001", "Draft revision conflict"],
        ["P0001", "Catalog quota exceeded"],
        ["42501", "Permission denied"],
        ["23505", "Duplicate record"],
        ["23514", "Constraint violation"],
        ["40P01", "Unexpected database deadlock"],
        ["57014", "Statement cancelled"],
        ["", "Ambiguous network response"]
    ];

    for (const [code, message] of permanentErrors) {
        const failure = {
            data: null,
            error: { code, message }
        };

        outcome = await runSequence([failure]);

        assert.equal(outcome.result, failure);
        assert.equal(outcome.attempts, 1);
        assert.deepEqual(outcome.delays, []);
    }

    pass("Eight permanent error classes are never retried");

    const conflict = {
        data: null,
        error: {
            code: "40001",
            message: "Draft revision conflict"
        }
    };

    outcome = await runSequence([
        contention, conflict
    ]);

    assert.equal(outcome.result, conflict);
    assert.equal(outcome.attempts, 2);
    assert.deepEqual(outcome.delays, [50]);

    pass("Retry stops immediately on revision conflict");

    for (const failure of [
        new Error("Network disconnected"),
        { code: "55P03", message: "Thrown exception" }
    ]) {
        const delays = [];

        const { retryCatalogLock } = loadModule(
            "lock-retry.ts", delays
        );

        let attempts = 0;

        await assert.rejects(
            retryCatalogLock(async () => {
                attempts++;
                throw failure;
            }),
            error => error === failure
        );

        assert.equal(attempts, 1);
        assert.deepEqual(delays, []);
    }

    pass("Thrown exceptions are propagated without replay");

    const { getCatalogCapacityError } = loadModule(
        "capacity-errors.ts"
    );

    const storageMessage = getCatalogCapacityError({
        code: "P0001",
        message: "Catalog storage limit reached"
    });

    assert.match(storageMessage, /storage limit/i);

    pass("Storage quota receives user-friendly message");

    const slotMessage = getCatalogCapacityError({
        code: "P0001",
        message: "Catalog limit reached for image_slots"
    });

    assert.match(slotMessage, /image limit/i);

    pass("Existing image slot error handling remains intact");

    assert.equal(
        getCatalogCapacityError(contention.error),
        null
    );

    pass("Lock contention is not misclassified as quota exhaustion");

    assert.equal(
        getCatalogCapacityError({
            code: "42501",
            message: "Catalog storage limit reached"
        }),
        null
    );

    pass("Permission errors cannot masquerade as quota errors");

    assert.equal(passed, 14);

    console.log(`\nAPPLICATION_RETRY_REGRESSION: ${passed}/14 passed`);
}

main().catch(error => {
    console.error(error);
    process.exitCode = 1;
});