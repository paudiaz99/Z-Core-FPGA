`timescale 1ns/1ps
module tb_r3_cdc_matrix;
 reg s=0,m=0;always #10 s=~s;always #5 m=~m;
 reg rs=0,rm=0,epoch=0,req=0,we=0;
 reg [25:0] addr=26'h1000;reg [127:0] wd=128'h55;
 wire ack,done,err,busy,fault,cr,cw;wire[1:0]len;wire[25:0]ca;wire[127:0]cd,rd;
 reg cack=0,cdone=0,ce=0,stale=0;reg[127:0]data=0;
 bst_cdc dut(.clk_s(s),.clk_m(m),.rst_s_n(rs),.rst_m_n(rm),.rst_epoch_n(epoch),
 .h_req(req),.h_we(we),.h_lenm1(2'd3),.h_addr(addr),.h_wdata(wd),
 .h_ack(ack),.h_done(done),.h_error(err),.h_rdata(rd),.h_busy(busy),.h_fault(fault),
 .c_req(cr),.c_we(cw),.c_lenm1(len),.c_addr(ca),.c_wdata(cd),
 .c_ack(cack),.c_done(cdone|stale),.c_rdata(data),.c_error(ce));
 // Backend pending work survives BOTH local resets. Only true backend-wide
 // reset resets its command/response state. Thus late completion is realistic.
 integer state=0,cnt=0,transactions=0,delay_ack=2,delay_done=12;
 always @(posedge m or negedge epoch)begin
 if(!epoch)begin state<=0;cnt<=0;cack<=0;cdone<=0;end
 else begin cack<=0;cdone<=0;
 case(state)
 0:if(cr)begin cnt<=delay_ack;state<=1;transactions=transactions+1;
   if(ca!==addr || cd!==wd || cw!==we)$fatal(1,"SAFETY FAIL CDC payload");end
 1:if(cnt==0)begin cack<=1;state<=2;cnt<=delay_done;end else cnt<=cnt-1;
 2:if(cnt==0)begin cdone<=1;data<=128'hcafebabef00d1234;state<=3;end else cnt<=cnt-1;
 3:if(!cr)state<=0;
 endcase end end
 task tick;begin @(negedge s);end endtask
 task cold;begin req=0;epoch=0;rs=0;rm=0;stale=0;repeat(4)tick;rs=1;rm=1;epoch=1;repeat(8)tick;
 if(busy)$fatal(1,"SAFETY FAIL cold link agreement");end endtask
 task normal;integer n;begin req=1;n=0;while(!ack&&n<100)begin tick;n=n+1;end
 if(!ack)$fatal(1,"SAFETY FAIL no ack");req=0;n=0;
 while(!done&&n<100)begin tick;n=n+1;end
 if(!done||err||rd!==128'hcafebabef00d1234)$fatal(1,"SAFETY FAIL normal completion");
 tick;repeat(4)tick;end endtask
 integer parity,dir,boundary,n,before_count;
 initial begin
 for(parity=0;parity<2;parity=parity+1)
 for(dir=0;dir<2;dir=dir+1)
 for(boundary=0;boundary<4;boundary=boundary+1)begin
 cold;delay_ack=2;delay_done=12;
 if(parity)normal;
 req=1;we=1;addr=26'h2340;wd=128'hfedcba9876543210;
 case(boundary)
 0:begin wait(cr);@(negedge m);end
 1:begin wait(cack);@(negedge m);end
 2:begin wait(ack);tick;end
 3:begin wait(cdone);@(negedge m);end
 endcase
 if(dir==0)rs=0;else rm=0;
 req=0;repeat(3)tick;rs=1;rm=1;
 before_count=transactions;
 // Delayed backend response must be quarantined, regardless of old parity.
 repeat(35)begin tick;if(done||ack||cr)$fatal(1,"SAFETY FAIL post-reset event parity=%0d dir=%0d boundary=%0d",parity,dir,boundary);end
 if(!fault || !busy)$fatal(1,"SAFETY FAIL reset did not quarantine");
 stale=1;req=1;repeat(8)begin tick;if(done||ack||cr)$fatal(1,"SAFETY FAIL stale response/replay");end
 stale=0;req=0;
 if(transactions!=before_count)$fatal(1,"SAFETY FAIL replayed write");
 $display("case parity=%0d resetdir=%0d boundary=%0d PASS quarantine",parity,dir,boundary);
 end
 cold;we=0;addr=26'h1000;wd=128'h55;normal;normal;
 $display("RESULT: PASS 16 reset-boundary cases, late responses, no replay, consecutive jobs");$finish;
 end
 initial begin #2000000;$fatal(1,"SAFETY FAIL matrix watchdog");end
endmodule
