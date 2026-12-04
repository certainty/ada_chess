with Board.TenByTwelve;
with UI.Gui;

procedure Ada_Chess is
   B : Board.TenByTwelve.Repr := Board.TenByTwelve.Start_Position;
   S: UI.Gui.State;
begin
   S := UI.Gui.MakeState(B);
   UI.Gui.Initialize(S);
   UI.Gui.Cycle(S);
end Ada_Chess;
