-------------------------------------------------------------------------------
-- Title      : tb_timer_ack_collision_pkg
-- Project    : Asylum
-------------------------------------------------------------------------------
-- File       : tb_timer_ack_collision_pkg.vhd
-- Author     : Mathieu Rosiere
-- Company    :
-- Created    : 2026-12-04
-- Platform   :
-- Standard   : VHDL'08
-------------------------------------------------------------------------------
-- Description:
--  Scenario ack_collision of tb_timer, from reset : a one-shot count from
--  C_INIT started by the release of timer_clear_i gives one interrupt event ;
--  the write of 1 to isr is swept from 0 to C_DELAY_MAX cycles after the
--  start. The monitors of tb_timer give the edge of the event and of the
--  write. An event before the write is cleared by it ; an event in the cycle
--  of the write, or after it, stays in isr (rw1c with priority "hw",
--  TIMER-B2). Each of the three orders is reached at least once.
-------------------------------------------------------------------------------
-- Copyright (c) 2026
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2026-12-04  1.0      mrosiere Created
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;

library uvvm_util;
context uvvm_util.uvvm_util_context;

library bitvis_vip_sbi;
use     bitvis_vip_sbi.sbi_bfm_pkg.all;

library asylum;
use     asylum.timer_csr_pkg.all;

library work;
use     work.tb_timer_bfm_pkg.all;

package tb_timer_ack_collision_pkg is

  -- Interrupt event swept around the write of 1 to isr
  procedure run
    (signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    ;signal   clear    : out   std_logic  -- timer_clear_i
    ;signal   mon      : in    t_tb_mon
    );

end package tb_timer_ack_collision_pkg;

package body tb_timer_ack_collision_pkg is

  -- One-shot from C_INIT : the event comes C_INIT + 1 edges after the
  -- release of timer_clear_i ; the write of isr is swept from 0 to
  -- C_DELAY_MAX cycles after the release
  constant C_INIT      : natural := 4;
  constant C_DELAY_MAX : natural := 10;

  procedure run
    (signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    ;signal   clear    : out   std_logic
    ;signal   mon      : in    t_tb_mon
    ) is
    variable v_order   : integer;                         -- Event edge - write edge
    variable v_before  : natural := 0;
    variable v_same    : natural := 0;
    variable v_after   : natural := 0;
  begin
    log(ID_SEQUENCER, "ack_collision : one-shot event around the write of 1 to isr", C_TB_SCOPE);
    write_init(C_INIT, "Initial value", clk, sbi_if);
    clear <= '1';
    wr(TIMER_CONTROL, C_CTRL_ENABLE, "Enable, counter held by timer_clear_i", clk, sbi_if);

    for delay in 0 to C_DELAY_MAX loop
      -- Start on a falling edge, write of isr delay cycles later
      cycles(0, clk);
      clear <= '0';
      cycles(delay, clk);
      wr(TIMER_ISR, x"01", "Write 1 to isr, " & to_string(delay) & " cycles after the start", clk, sbi_if);
      cycles(C_INIT + C_DELAY_MAX + 4, clk);              -- The event is done

      v_order := mon.event_cyc - mon.write_cyc;
      if    v_order < 0
      then
        v_before := v_before + 1;
        chk(TIMER_ISR, x"00", "Event before the write of 1 : cleared"      , clk, sbi_if);
      elsif v_order = 0
      then
        v_same   := v_same   + 1;
        chk(TIMER_ISR, x"01", "Event in the cycle of the write of 1 : kept", clk, sbi_if);
      else
        v_after  := v_after  + 1;
        chk(TIMER_ISR, x"01", "Event after the write of 1 : latched"       , clk, sbi_if);
      end if;

      -- Counter reloaded and held, isr cleared
      clear <= '1';
      wr(TIMER_ISR, x"01", "Clear isr", clk, sbi_if);
    end loop;

    check_value(v_before > 0, TB_ERROR, "An event before the write of 1"         , C_TB_SCOPE);
    check_value(v_same   > 0, TB_ERROR, "An event in the cycle of the write of 1", C_TB_SCOPE);
    check_value(v_after  > 0, TB_ERROR, "An event after the write of 1"          , C_TB_SCOPE);
  end procedure;

end package body tb_timer_ack_collision_pkg;
