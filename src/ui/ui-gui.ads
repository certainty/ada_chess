with Board.TenByTwelve;
with interfaces.C; use Interfaces.C;

package UI.Gui is
   type State is record
      B: Board.TenByTwelve.Repr;
      Board_Size : Positive := 80;
      Is_Deinitialized : Boolean := False;
   end record;
   
   function MakeState(B: Board.TenByTwelve.Repr) return State;
   procedure Initialize(S: in out State);
   procedure Deinitialize(S: in out State);
   procedure Cycle(S: in out State);
   procedure Handle_Input(S: in out State);
   procedure Update(S: in out State);
   procedure Draw(S: State);   
end UI.Gui;
