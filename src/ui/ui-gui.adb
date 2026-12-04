with Raylib; use Raylib;

package body UI.Gui is
   CELL_SIZE : constant := 20;

   function MakeState(B: Board.TenByTwelve.Repr) return State is
   begin
      return (B => B, Board_Size => 80, Is_Deinitialized => False);
   end MakeState;
   
   procedure Initialize (S : in out State) is
   begin
      InitWindow
        (int (S.Board_Size * CELL_SIZE),
         int (S.Board_Size * CELL_SIZE),
         "Ada Chess");
   end Initialize;

   procedure Deinitialize (S : in out State) is
   begin
      if not S.Is_Deinitialized then
         CloseWindow;
      end if;
      S.Is_Deinitialized := True;
   end Deinitialize;

   procedure Cycle (S : in out State) is
   begin
      while not WindowShouldClose loop
         Handle_Input (S);
         Update (S);
         Draw (S);
      end loop;
   end Cycle;

   procedure Handle_Input (S : in out State) is
   begin
      null;
   end Handle_Input;

   procedure Update (S : in out State) is
   begin
      null;
   end Update;

   procedure Draw (S : State) is
   begin
      ClearBackground (Raylib.WHITE);
   end Draw;
end UI.Gui;
