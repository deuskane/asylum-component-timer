-------------------------------------------------------------------------------
-- Title      : timer
-- Project    : 
-------------------------------------------------------------------------------
-- File       : timer.vhd
-- Author     : Mathieu Rosiere
-- Company    : 
-- Created    : 2017-04-12
-- Last update: 2025-11-02
-- Platform   : 
-- Standard   : VHDL'93/02
-------------------------------------------------------------------------------
-- Description:
-------------------------------------------------------------------------------
-- Copyright (c) 2017 
-------------------------------------------------------------------------------
-- Revisions  :
-- Date       Version Author   Description
-- 2017-04-12 1.0     mrosiere Created
-- 2018-06-01 1.1     mrosiere Move Event in dedicated register	
-- 2021-11-20 1.2     mrosiere Fix timer_event_r clear condition	
-- 2025-11-01 2.0     mrosiere Use CSR, full rework
-- 2026-11-16 2.1     mrosiere Interrupt event on the counter reaching 0
-- 2026-11-16 2.2     mrosiere Initial value updated at once on the write of byte3
-- 2026-12-04 2.3     mrosiere isr rw1c with priority "hw" (GIC_core isr_set_o) :
--                             an event in the cycle of a software clear is kept
-------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.numeric_std.ALL;
library asylum;
use     asylum.timer_csr_pkg.ALL;
use     asylum.pbi_pkg.all;
use     asylum.GIC_pkg.all;

entity timer is

  port (
    clk_i            : in    std_logic;
    arst_b_i         : in    std_logic; -- asynchronous reset

    -- External Interface
    timer_disable_i  : in    std_logic;
    timer_clear_i    : in    std_logic;

    -- Debug
    timer_cnt_o      : out   std_logic_vector(31 downto 0);

    -- To/From IT Ctrl
    it_o             : out   std_logic;

    -- To/From IT Bank
    sw2hw_i          : in    timer_sw2hw_t;
    hw2sw_o          : out   timer_hw2sw_t
    );

end entity timer;

architecture rtl of timer is

  ---------------------------------------------
  -- Register
  ---------------------------------------------
  signal timer_init_wr : std_logic_vector(32-1 downto 0);
  signal timer_init_r  : std_logic_vector(32-1 downto 0);
  signal timer_init    : std_logic_vector(32-1 downto 0);
  signal timer_cnt_r   : unsigned        (32-1 downto 0);
  signal timer_rst     : std_logic;
  signal timer_cke     : std_logic;
  signal timer_done    : std_logic;
  signal timer_restart : std_logic;
  signal timer_dec_r   : std_logic;
  signal timer_event   : std_logic;

  signal gic_it        : std_logic_vector(1-1 downto 0);
  
begin  -- architecture rtl

  ---------------------------------------------
  -- Timer counter
  ---------------------------------------------
  -- The 32-bit initial value is updated at once on the write of byte3
  -- (written last) : a reload never uses a partially written value.
  -- The new value is used in the cycle of the byte3 write strobe, so a
  -- reload right after the write (control.clear released by the next
  -- access) already uses it.
  timer_init_wr <= sw2hw_i.timer_byte3.value &
                   sw2hw_i.timer_byte2.value &
                   sw2hw_i.timer_byte1.value &
                   sw2hw_i.timer_byte0.value;

  process (clk_i, arst_b_i)
  begin
    if (arst_b_i = '0')
    then
      timer_init_r <= (others => '0');
    elsif (rising_edge(clk_i))
    then
      if (sw2hw_i.timer_byte3.we = '1')
      then
        timer_init_r <= timer_init_wr;
      end if;
    end if;
  end process;

  timer_init    <= timer_init_wr when (sw2hw_i.timer_byte3.we = '1') else
                   timer_init_r;
  
  process (clk_i)
  begin
    if (rising_edge(clk_i))
    then
      if (timer_rst = '1')
      then
        timer_cnt_r <= unsigned(timer_init);
      elsif (timer_cke  = '1' and
             timer_done = '0')
      then
        timer_cnt_r <= timer_cnt_r-1;
      end if;
    end if;
  end process;

  ---------------------------------------------
  -- Timer counter Control
  ---------------------------------------------
  timer_cke     <= sw2hw_i.control.enable(0) and not timer_disable_i;
  timer_rst     <= sw2hw_i.control.clear(0)  or      timer_clear_i  or timer_restart;
  timer_done    <= '1' when timer_cnt_r = 0 else '0';
  timer_restart <= sw2hw_i.control.autostart(0) and timer_done;
  timer_cnt_o   <= std_logic_vector(timer_cnt_r);
  
  ---------------------------------------------
  -- Timer event
  -- One cycle pulse when the counter reaches 0 by a decrement.
  -- A counter held at 0 (one-shot done, stopped, loaded with 0)
  -- is not an event.
  ---------------------------------------------
  process (clk_i, arst_b_i)
  begin
    if (arst_b_i = '0')
    then
      timer_dec_r <= '0';
    elsif (rising_edge(clk_i))
    then
      timer_dec_r <= timer_cke and not timer_done and not timer_rst;
    end if;
  end process;

  timer_event   <= timer_done and timer_dec_r;

  ---------------------------------------------
  -- Interruption
  ---------------------------------------------

  hw2sw_o.isr.we    <= '1';

  gic_it(0)         <= timer_event;
  
  ins_GIC_core : GIC_core
  port map(
    itm_o     => it_o              ,
    its_i     => gic_it            ,
    isr_i     => sw2hw_i.isr.value ,
    isr_set_o => hw2sw_o.isr.value ,
    imr_i     => sw2hw_i.imr.enable
    );
  
end architecture rtl;
