(function () {
  "use strict";

  // Append conversational answers without replacing an existing worksheet.
  // The authorization guard is intentionally required because this mutates
  // the user's workbook.
  async function jsAppendInsightFlowQaEntry(optionsJson) {
    await window.waitForOfficeReady();
    if (typeof Excel === "undefined") {
      return { success: false, processedRows: 0, error: "Excel context unallocated" };
    }

    let opts;
    try {
      opts = JSON.parse(optionsJson);
    } catch (err) {
      return { success: false, processedRows: 0, error: "Invalid Q&A options: " + err.toString() };
    }

    if (!await window.insightflowRequireMutationAuthorization("", "worksheet.create")) {
      return { success: false, processedRows: 0, error: "Excel mutation authorization denied." };
    }

    const sheetName = "InsightFlow_QA";
    const columns = [
      "Timestamp",
      "Question",
      "Answer",
      "Result",
      "Source worksheet",
      "Privacy mode"
    ];
    const row = [[
      String(opts.timestamp || new Date().toISOString()),
      String(opts.question || ""),
      String(opts.answer || ""),
      String(opts.result || ""),
      String(opts.sourceWorksheet || ""),
      String(opts.privacyMode || "Local only")
    ]];

    return await Excel.run(async function (context) {
      const worksheets = context.workbook.worksheets;
      const existing = worksheets.getItemOrNullObject(sheetName);
      existing.load(["isNullObject", "name"]);
      await context.sync();

      const sheet = existing.isNullObject ? worksheets.add(sheetName) : existing;
      const used = sheet.getUsedRangeOrNullObject(true);
      used.load(["isNullObject", "rowCount", "columnCount", "rowIndex"]);
      await context.sync();

      let nextRow = 0;
      if (!used.isNullObject && used.rowCount > 0) {
        nextRow = used.rowIndex + used.rowCount;
      } else {
        const header = sheet.getRangeByIndexes(0, 0, 1, columns.length);
        header.values = [columns];
        header.format.font.bold = true;
        nextRow = 1;
      }

      const output = sheet.getRangeByIndexes(nextRow, 0, 1, columns.length);
      output.values = [row[0].map(value => /^[\s]*[=+@-]/.test(value) ? "'" + value : value)];
      if (nextRow === 1) sheet.getUsedRange().format.autofitColumns();
      await context.sync();
      {
        sheet.getRangeByIndexes(0,1,nextRow+1,1).format.columnWidth = 260;
        sheet.getRangeByIndexes(0,2,nextRow+1,1).format.columnWidth = 430;
        sheet.getRangeByIndexes(0,3,nextRow+1,1).format.columnWidth = 230;
        output.format.wrapText = true;
        output.format.autofitRows();
      }
      if (!opts.keepSourceActive) {
        sheet.activate();
      }
      await context.sync();
      return { success: true, processedRows: 1, error: null, sheetName: sheetName };
    }).catch(function (err) {
      return { success: false, processedRows: 0, error: err.toString() };
    });
  }

  window.jsAppendInsightFlowQaEntry = jsAppendInsightFlowQaEntry;
})();
