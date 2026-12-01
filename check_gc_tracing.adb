--  Randomised check of the tracing collectors in Garbage_Collection (seed 8086). The heap is private, so the
--  harness mirrors the object graph (roots, edges, live set, ages) and compares after every collection.
--    * Run_Mark_And_Sweep leaves exactly the nodes reachable from the roots; survivors age by one
--    * Run_Minor_Collection never frees a node reachable from a root or an old node, frees every other young
--      node, never touches old nodes, and promotes young survivors to age 1
--    * Remove_Root in a tracing program must not free a node that is still reachable through edges
with Ada.Text_IO; use Ada.Text_IO;
with Ada.Command_Line;
with Garbage_Collection; use Garbage_Collection;
procedure Check_GC_Tracing is
   --  Deterministic 64-bit LCG (Knuth MMIX constants), seed 8086
   type U64 is mod 2**64;
   Rng_State : U64 := 8086;
   function Rand (N : Positive) return Natural is
   begin
      Rng_State := Rng_State * 6364136223846793005 + 1442695040888963407;
      return Natural ((Rng_State / 2**33) mod U64 (N));
   end Rand;

   subtype Id is Node_ID range 1 .. Max_Nodes;
   Pool : constant := 16;   --  operations concentrate on the first 16 slots so that roots, edges and frees meet
   type Bool_Vec is array (Id) of Boolean;
   type Age_Vec is array (Id) of Natural;
   Bad_Major, Bad_Minor, Bad_Remove_Root, Bad_Age, Exceptions, Runs, Dangling : Natural := 0;

   Active : Bool_Vec;
   Age    : Age_Vec;
   Edges  : array (Id, Id) of Natural;
   Root   : Bool_Vec;

   procedure Reset is
   begin
      Initialize;
      Active := [others => False]; Age := [others => 0]; Edges := [others => [others => 0]]; Root := [others => False];
   end Reset;

   function Reach (Start : Bool_Vec) return Bool_Vec is
      Seen : Bool_Vec := [others => False];
      Work : array (1 .. 4 * Max_Nodes) of Id;
      Top  : Natural := 0;
      Cur  : Id;
   begin
      for N in Id loop
         if Start (N) and then Active (N) then Seen (N) := True; Top := Top + 1; Work (Top) := N; end if;
      end loop;
      while Top > 0 loop
         Cur := Work (Top); Top := Top - 1;
         for T in Id loop
            if Edges (Cur, T) > 0 and then Active (T) and then not Seen (T) then
               Seen (T) := True; Top := Top + 1; Work (Top) := T;
            end if;
         end loop;
      end loop;
      return Seen;
   end Reach;

   procedure Mirror_Frees is   --  mirror whatever the package freed
   begin
      for N in Id loop
         if Active (N) and then not Is_Allocated (N) then
            Active (N) := False; Age (N) := 0; Root (N) := False;
            for T in Id loop Edges (N, T) := 0; end loop;
         end if;
      end loop;
   end Mirror_Frees;

   procedure One_Run is
   begin
      Reset;
      for Step in 1 .. 400 loop
         declare
            Op : constant Natural := Rand (100);
            A  : constant Id := Id (1 + Rand (Pool));
            B  : constant Id := Id (1 + Rand (Pool));
         begin
            if Op < 25 then
               begin
                  declare N : constant Node_ID := Allocate;
                  begin
                     Active (N) := True; Age (N) := 0; Root (N) := False;
                     for T in Id loop Edges (N, T) := 0; end loop;
                  end;
               exception when Out_Of_Memory_Error => null;
               end;
            elsif Op < 35 then
               if Active (A) then Add_Root (A); Root (A) := True; end if;
            elsif Op < 42 then
               if Root (A) then
                  --  a tracing program: edges are not counted, so dropping a root must only drop the root
                  Remove_Root (A); Root (A) := False;
                  declare R : constant Bool_Vec := Reach (Root);
                  begin
                     for N in Id loop
                        if Active (N) and then R (N) and then not Is_Allocated (N) then
                           Bad_Remove_Root := Bad_Remove_Root + 1; Active (N) := False;
                           for T in Id loop Edges (N, T) := 0; end loop;
                           Root (N) := False;
                        end if;
                     end loop;
                  end;
                  Mirror_Frees;
               end if;
            elsif Op < 70 then
               if Active (A) and then Active (B) then
                  begin Add_Edge (A, B); Edges (A, B) := Edges (A, B) + 1;
                  exception when Max_Edges_Error => null; end;
               end if;
            elsif Op < 78 then
               if Edges (A, B) > 0 then Remove_Edge (A, B); Edges (A, B) := Edges (A, B) - 1; end if;
            elsif Op < 90 then
               --  major collection
               declare
                  Exp : constant Bool_Vec := Reach (Root);
                  Old_Age : constant Age_Vec := Age;
               begin
                  Run_Mark_And_Sweep;
                  for N in Id loop
                     if Is_Allocated (N) /= Exp (N) then Bad_Major := Bad_Major + 1; exit; end if;
                  end loop;
                  for N in Id loop
                     if Exp (N) then
                        Age (N) := Old_Age (N) + 1;
                        if Get_Age (N) /= Age (N) then Bad_Age := Bad_Age + 1; exit; end if;
                     end if;
                  end loop;
                  for N in Id loop
                     if Active (N) and then not Exp (N) then
                        Active (N) := False; Age (N) := 0; Root (N) := False;
                        for T in Id loop Edges (N, T) := 0; end loop;
                     end if;
                  end loop;
               end;
            else
               --  minor collection
               declare
                  Start : Bool_Vec := Root;
                  Exp : Bool_Vec;
                  Old : constant Bool_Vec := [for N in Id => Active (N) and then Age (N) > 0];
                  Young : constant Bool_Vec := [for N in Id => Active (N) and then Age (N) = 0];
                  Fail : Boolean := False;
               begin
                  for N in Id loop if Old (N) then Start (N) := True; end if; end loop;
                  Exp := Reach (Start);
                  Run_Minor_Collection;
                  for N in Id loop
                     if Old (N) and then not Is_Allocated (N) then Fail := True; end if;
                     if Young (N) and then Is_Allocated (N) /= Exp (N) then Fail := True; end if;
                     if Young (N) and then Exp (N) then
                        Age (N) := 1;
                        if Get_Age (N) /= 1 then Bad_Age := Bad_Age + 1; end if;
                     end if;
                     if Old (N) and then Get_Age (N) /= Age (N) then Bad_Age := Bad_Age + 1; end if;
                  end loop;
                  if Fail then Bad_Minor := Bad_Minor + 1; end if;
                  for N in Id loop
                     if Young (N) and then not Exp (N) then
                        Active (N) := False; Age (N) := 0; Root (N) := False;
                        for T in Id loop Edges (N, T) := 0; end loop;
                     end if;
                  end loop;
               end;
            end if;
            --  no live node may point at a freed one (that would be a dangling reference)
            for N in Id loop
               if Active (N) then
                  for T in Id loop
                     if Edges (N, T) > 0 and then not Active (T) then Dangling := Dangling + 1; end if;
                  end loop;
               end if;
            end loop;
         end;
      end loop;
   exception
      when others => Exceptions := Exceptions + 1;
   end One_Run;
begin
   for I in 1 .. 400 loop Runs := Runs + 1; One_Run; end loop;
   Put_Line ("runs" & Natural'Image (Runs));
   Put_Line ("major collection: wrong survivor set:     " & Natural'Image (Bad_Major));
   Put_Line ("minor collection: wrong survivor set:     " & Natural'Image (Bad_Minor));
   Put_Line ("age bookkeeping errors:                    " & Natural'Image (Bad_Age));
   Put_Line ("Remove_Root freed a still-reachable node:  " & Natural'Image (Bad_Remove_Root));
   Put_Line ("dangling references to freed nodes:        " & Natural'Image (Dangling));
   Put_Line ("runs ended by an exception:                " & Natural'Image (Exceptions));
   if Bad_Major + Bad_Minor + Bad_Age + Bad_Remove_Root + Dangling + Exceptions > 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Check_GC_Tracing;
