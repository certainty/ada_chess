with Board.TenByTwelve;

procedure Ada_Chess is
   B : Board.TenByTwelve.Repr := Board.TenByTwelve.Start_Position;
   V : Board.View;
begin
   Board.Print (Board.TenByTwelve.Project (B));
end Ada_Chess;
