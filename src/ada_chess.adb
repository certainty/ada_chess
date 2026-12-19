with Ada.Text_IO;
with Ada.Command_Line;
with Chess;
with Chess.Engine;
with Interfaces;

procedure Ada_Chess is
   use Chess;
   use Chess.Engine;
   use Interfaces;

   Pos   : Position_Type;
   Moves : Move_Array;
   Count : Natural;

   function File_Char (File : File_Type) return Character is
     (case File is
        when A => 'a', when B => 'b', when C => 'c', when D => 'd',
        when E => 'e', when F => 'f', when G => 'g', when H => 'h');
begin
   Initialize;

   if Ada.Command_Line.Argument_Count >= 2
     and then Ada.Command_Line.Argument (1) = "--perft"
   then
      declare
         Depth : constant Natural :=
           Natural'Value (Ada.Command_Line.Argument (2));
         Nodes : Unsigned_64;
      begin
         Pos := Start_Position;
         Nodes := Perft (Pos, Depth);
         Ada.Text_IO.Put_Line ("perft(" & Natural'Image (Depth) & ") ="
                               & Unsigned_64'Image (Nodes));
      end;
   else
      Pos := Start_Position;
      Legal_Moves (Pos, Moves, Count);
      Ada.Text_IO.Put_Line ("Legal moves from start:" & Natural'Image (Count));
      for I in 0 .. Count - 1 loop
         Ada.Text_IO.Put_Line ("  "
           & File_Char (Moves (I).Source.File)
           & Rank_Type'Image (Moves (I).Source.Rank)
           & " -> "
           & File_Char (Moves (I).Target.File)
           & Rank_Type'Image (Moves (I).Target.Rank));
      end loop;
   end if;
end Ada_Chess;
