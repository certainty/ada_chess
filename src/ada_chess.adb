with Board.TenByTwelve;
with UI.Gui;

procedure Ada_Chess is
   S: UI.Gui.State_Type;
begin
   S := UI.Gui.Init_State;
   UI.Gui.Run_Game_Loop (S);
end Ada_Chess;
