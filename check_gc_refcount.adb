--  Randomised check of the reference-counting mode of Garbage_Collection (seed 1984), acyclic graphs only
--  (edges always go from a lower to a higher slot): Get_Ref_Count of every live node equals its number of root
--  entries plus the incoming edges from live nodes, and a node that was referenced and lost its last reference
--  is freed (cascading to its children).
with Ada.Text_IO; use Ada.Text_IO;
with Ada.Command_Line;
with Garbage_Collection; use Garbage_Collection;
procedure Check_GC_Refcount is
   type U64 is mod 2**64;
   Rng_State : U64 := 1984;
   function Rand (N : Positive) return Natural is
   begin
      Rng_State := Rng_State * 6364136223846793005 + 1442695040888963407;
      return Natural ((Rng_State / 2**33) mod U64 (N));
   end Rand;

   subtype Id is Node_ID range 1 .. Max_Nodes;
   Pool : constant := 16;
   Bad_Count, Bad_Free, Exceptions : Natural := 0;
   Active, Root, Ever : array (Id) of Boolean;
   Edges : array (Id, Id) of Natural;

   procedure One_Run is
   begin
      Initialize;
      Active := [others => False]; Root := [others => False]; Ever := [others => False];
      Edges := [others => [others => 0]];
      for Step in 1 .. 300 loop
         declare
            Op : constant Natural := Rand (100);
            A : constant Id := Id (1 + Rand (Pool));
            B : constant Id := Id (1 + Rand (Pool));
         begin
            if Op < 25 then
               begin
                  declare N : constant Node_ID := Allocate; begin
                     Active (N) := True; Root (N) := False; Ever (N) := False;
                     for T in Id loop Edges (N, T) := 0; end loop;
                  end;
               exception when Out_Of_Memory_Error => null;
               end;
            elsif Op < 40 then
               if Active (A) then Add_Root (A); Root (A) := True; Ever (A) := True; end if;
            elsif Op < 55 then
               if Root (A) then Remove_Root (A, Ref_Counting); Root (A) := False; end if;
            elsif Op < 80 then
               if A < B and then Active (A) and then Active (B) then
                  begin Add_Edge (A, B, Ref_Counting); Edges (A, B) := Edges (A, B) + 1; Ever (B) := True;
                  exception when Max_Edges_Error => null; end;
               end if;
            else
               if A < B and then Edges (A, B) > 0 then
                  Remove_Edge (A, B, Ref_Counting); Edges (A, B) := Edges (A, B) - 1;
               end if;
            end if;
            --  mirror frees
            for N in Id loop
               if Active (N) and then not Is_Allocated (N) then
                  Active (N) := False; Root (N) := False;
                  for T in Id loop Edges (N, T) := 0; end loop;
               end if;
            end loop;
            for N in Id loop
               if Active (N) then
                  declare Expect : Natural := (if Root (N) then 1 else 0); begin
                     for F in Id loop if Active (F) then Expect := Expect + Edges (F, N); end if; end loop;
                     if Get_Ref_Count (N) /= Expect then Bad_Count := Bad_Count + 1; end if;
                     if Expect = 0 and then Ever (N) then Bad_Free := Bad_Free + 1; end if;
                  end;
               end if;
            end loop;
         end;
      end loop;
   exception when others => Exceptions := Exceptions + 1;
   end One_Run;
begin
   for I in 1 .. 400 loop One_Run; end loop;
   Put_Line ("runs 400 (reference counting, acyclic)");
   Put_Line ("wrong reference counts:                " & Natural'Image (Bad_Count));
   Put_Line ("referenced node with no refs not freed:" & Natural'Image (Bad_Free));
   Put_Line ("runs ended by an exception:            " & Natural'Image (Exceptions));
   if Bad_Count + Bad_Free + Exceptions > 0 then Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure); end if;
end Check_GC_Refcount;
