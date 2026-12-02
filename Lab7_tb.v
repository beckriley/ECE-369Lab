`timescale 1ns / 1ps

// ============================================================================
// ECE 369A - Lab 7: VBSME processor integration testbench
//
// DUT: Top from Lab7_Updated_Files/TopLevel.v
// Runs the five cases in the updated vbsme.s (the five-test Lab 7 starter).
// Expected results are (row, col):
//    Test 1: ( 3,  2)       Test 2: (16,  0)
//    Test 3: (12,  0)       Test 4: ( 8,  3)
//    Test 5: ( 5, 16)
//
// Requirements:
//   * InstructionMemory.v must load instruction_memory.mem (MIPSHelper output).
//   * DataMemory.v must load data_memory.mem (3108 words / 4096-word array).
//   * Use Top (not FPGATop) as the DUT; no physical clock divider is needed.
//   * This testbench is a simulation source and should NOT be synthesized.
//
// Completion detection:
//   vbsme ends with two writebacks to $v0/$v1 followed by jr $ra.
//   In the user's five-stage pipeline, when jr is in MEM, the last return
//   value ($v1) is in WB.  Therefore we check results just AFTER the next
//   positive edge, allowing the WB and BestCol nonblocking updates to settle.
//   This avoids guessing how many stall cycles each test will take.
//
// Optional simulator plusargs:
//   +TEST_COUNT=1   Stop after Test 1 for a quicker initial check.
//   +MAX_CYCLES=8000000   Override the default 12,000,000-cycle timeout.
// ============================================================================

module Lab7_tb;

    reg Clk = 1'b0;
    reg Reset = 1'b1;

    wire [31:0] PCResult;
    wire [31:0] WriteData;
    wire [31:0] BestRow;
    wire [31:0] BestCol;

    Top dut (
        .Clk       (Clk),
        .Reset     (Reset),
        .PCResult  (PCResult),
        .WriteData (WriteData),
        .BestRow   (BestRow),
        .BestCol   (BestCol)
    );

    // Fast simulated CPU clock (10 ns period). Do not instantiate ClkDiv here.
    always #5 Clk = ~Clk;

    reg [31:0] expected_row [0:4];
    reg [31:0] expected_col [0:4];

    integer cycle_count = 0;
    integer stall_count = 0;
    integer redirect_count = 0;
    integer tests_done = 0;
    integer errors = 0;
    integer test_limit = 5;
    integer max_cycles = 12000000;
    integer current_test;
    reg stopping = 1'b0;
    reg [31:0] final_row;
    reg [31:0] final_col;

    task check_results;
        input integer test_index;
        begin
            if (BestRow !== expected_row[test_index] ||
                BestCol !== expected_col[test_index]) begin
                $display("FAIL Test %0d: display coordinates got (%0d,%0d); expected (%0d,%0d)",
                         test_index + 1, BestRow, BestCol,
                         expected_row[test_index], expected_col[test_index]);
                errors = errors + 1;
            end else begin
                $display("PASS Test %0d: best coordinates = (%0d,%0d)",
                         test_index + 1, BestRow, BestCol);
            end

            // VBSME returns its final row in $v0 (2) and column in $v1 (3).
            if (dut.rf.registers[2] !== expected_row[test_index] ||
                dut.rf.registers[3] !== expected_col[test_index]) begin
                $display("FAIL Test %0d: return registers $v0=%0d, $v1=%0d; expected (%0d,%0d)",
                         test_index + 1,
                         dut.rf.registers[2], dut.rf.registers[3],
                         expected_row[test_index], expected_col[test_index]);
                errors = errors + 1;
            end else begin
                $display("PASS Test %0d: $v0=%0d and $v1=%0d",
                         test_index + 1,
                         dut.rf.registers[2], dut.rf.registers[3]);
            end
        end
    endtask

    task print_summary_and_finish;
        begin
            $display("====================================================");
            $display("LAB 7 SUMMARY");
            $display("  Test cases completed: %0d / %0d", tests_done, test_limit);
            $display("  CPU cycles:           %0d", cycle_count);
            $display("  Hazard stall cycles:  %0d", stall_count);
            $display("  MEM redirects:        %0d", redirect_count);
            $display("  Errors:               %0d", errors);
            if (errors == 0 && tests_done == test_limit)
                $display("LAB 7: PASS");
            else
                $display("LAB 7: FAIL");
            $display("====================================================");
            $finish;
        end
    endtask

    initial begin
        expected_row[0] = 32'd3;   expected_col[0] = 32'd2;
        expected_row[1] = 32'd16;  expected_col[1] = 32'd0;
        expected_row[2] = 32'd12;  expected_col[2] = 32'd0;
        expected_row[3] = 32'd8;   expected_col[3] = 32'd3;
        expected_row[4] = 32'd5;   expected_col[4] = 32'd16;

        if ($value$plusargs("TEST_COUNT=%d", test_limit)) begin
            if (test_limit < 1 || test_limit > 5) begin
                $display("ERROR: TEST_COUNT must be between 1 and 5");
                $finish;
            end
        end
        if ($value$plusargs("MAX_CYCLES=%d", max_cycles)) begin
            if (max_cycles < 1) begin
                $display("ERROR: MAX_CYCLES must be positive");
                $finish;
            end
        end

        // Let the memory modules run their initial $readmemh blocks.
        #1;
        if (dut.im.memory[0] !== 32'h20040000) begin
            $display("FAIL instruction memory: first instruction should be addi $a0,$zero,0 (20040000), got %h",
                     dut.im.memory[0]);
            $display("Check instruction_memory.mem and Vivado's memory initialization file settings.");
            errors = errors + 1;
        end else begin
            $display("PASS instruction_memory.mem begins with the expected Lab 7 program");
        end

        // Check data at the start of each of the five test cases, including
        // addresses beyond the old Lab 6 memory depth of 1024 words.
        if (dut.dm.memory[0]    !== 32'd16 ||  // Test 1 row count
            dut.dm.memory[292]  !== 32'd32 ||  // Test 2 row count
            dut.dm.memory[1448] !== 32'd16 ||  // Test 3 row count
            dut.dm.memory[1740] !== 32'd16 ||  // Test 4 row count
            dut.dm.memory[2064] !== 32'd32 ||  // Test 5 row count
            dut.dm.memory[3107] !== 32'd10) begin // Last word of Test 5 window
            $display("FAIL data_memory.mem: missing/incorrect test data or memory too small");
            errors = errors + 1;
        end else begin
            $display("PASS data_memory.mem loaded, including data beyond word 1023");
        end

        // Stop immediately if the required .mem files are missing/wrong,
        // rather than wasting millions of cycles waiting for a bad program.
        if (errors != 0) begin
            stopping = 1'b1;
            print_summary_and_finish();
        end

        // Hold reset for several clock edges; check observable outputs.
        repeat (4) @(negedge Clk);
        #1;
        if (dut.PC !== 32'd0 || BestRow !== 32'd0 || BestCol !== 32'd0) begin
            $display("FAIL reset: PC=%h BestRow=%h BestCol=%h", dut.PC, BestRow, BestCol);
            errors = errors + 1;
        end else begin
            $display("PASS reset clears PC and both display coordinates");
        end

        Reset = 1'b0;
        $display("Running up to %0d VBSME test(s) (timeout %0d CPU cycles)...",
                 test_limit, max_cycles);
    end

    // Monitor on positive edges. The state visible before this clock edge is
    // the pipeline state that will produce the next WB and MEM redirect action.
    always @(posedge Clk) begin
        if (Reset !== 1'b1 && stopping !== 1'b1) begin
            cycle_count = cycle_count + 1;

            if (dut.InsertBubble === 1'b1) begin
                stall_count = stall_count + 1;
                if (dut.PCWrite !== 1'b0 ||
                    dut.IF_ID_Write !== 1'b0) begin
                    $display("FAIL cycle %0d: bubble asserted without PC/IF-ID stall", cycle_count);
                    errors = errors + 1;
                end
            end
            if (dut.MemRedirect === 1'b1)
                redirect_count = redirect_count + 1;

            if ((cycle_count % 1000000) == 0)
                $display("Progress: %0d cycles, %0d/%0d tests complete",
                         cycle_count, tests_done, test_limit);

            if (cycle_count >= max_cycles) begin
                $display("FAIL timeout: processor did not complete all selected tests");
                errors = errors + 1;
                stopping = 1'b1;
                print_summary_and_finish();
            end

            // The only jr $ra in the generated program is at the end of vbsme.
            // Check at the JR MEM-stage redirect, NOT at the $v1 initialization
            // near the start of each test.
            if (dut.JumpReg_MEM === 1'b1 && dut.MemRedirect === 1'b1) begin
                if (tests_done >= 5) begin
                    $display("FAIL unexpected extra vbsme return");
                    errors = errors + 1;
                end else begin
                    current_test = tests_done;
                    tests_done = tests_done + 1;

                    // Let the posedge register writes and BestRow/BestCol NBAs
                    // complete before checking the just-finished test case.
                    #1;
                    check_results(current_test);

                    if (tests_done == test_limit) begin
                        stopping = 1'b1;
                        final_row = BestRow;
                        final_col = BestCol;
                        // After the fifth case, main enters 'j end_program'.
                        // For TEST_COUNT=1..4, main instead proceeds to the
                        // next test, so don't expect coordinates to stay fixed.
                        if (test_limit == 5) begin
                            repeat (15) @(negedge Clk);
                            if (BestRow !== final_row || BestCol !== final_col) begin
                                $display("FAIL final display values changed after VBSME returned");
                                errors = errors + 1;
                            end
                        end
                        if (stall_count == 0) begin
                            $display("FAIL no hazard stalls observed");
                            errors = errors + 1;
                        end
                        print_summary_and_finish();
                    end
                end
            end
        end
    end

endmodule
