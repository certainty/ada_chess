with Raylib;         use Raylib;
with Ada.Exceptions; use Ada.Exceptions;
with Chess;

package body UI.Gui is
   function Init_State return State_Type is
      S : State_Type;
   begin
      return S;
   end Init_State;

   procedure Run_Game_Loop (S : in out State_Type) is
   begin
      InitWindow
        (int (S.Board_Dimensions) + int (S.Panel_Width),
         int (S.Board_Dimensions),
         "chess");
      Init_Piece_Sprites (S);

      SetTargetFPS (60);
      loop
         exit when WindowShouldClose;
         BeginDrawing;

         ClearBackground (Raylib.LIGHTGRAY);
         Draw_Borders (S);
         Draw_Squares (S);

         EndDrawing;
      end loop;
      CloseWindow;

   end Run_Game_Loop;

   procedure Draw_Borders (S : State_Type) is
      Rect      : Rectangle;
      Center    : Vector2;
      Font_Size : constant C_Float := 20.0;
   begin
      for Rank in Chess.Rank_Type loop
         Rect := Border_Rank_Rect (S, Rank);
         Center := Rect_Center_Position (Rect, Font_Size, Font_Size);
         DrawText
           (Rank'Image,
            int (Center.x),
            int (Center.y),
            int (Font_Size),
            Black);
      end loop;

      for File in Chess.File_Type loop
         Rect := Border_File_Rect (S, File);
         Center := Rect_Center_Position (Rect, Font_Size, Font_Size);
         DrawText
           (File'Image,
            int (Center.x),
            int (Center.y),
            int (Font_Size),
            Black);
      end loop;
   end Draw_Borders;

   procedure Draw_Squares (S : State_Type) is
      Rect   : Rectangle;
      Square : Chess.Square_Type;
      Ref    : Chess.Square_Ref;
   begin
      for Rank in Chess.Rank_Type loop
         for File in Chess.File_Type loop
            Square := (File, Rank);
            Rect := Square_Rect (S, Square);
            Ref := Chess.Get_Square_Ref (S.Position, Square);

            case Chess.Square_Color (Square) is
               when Chess.Dark  =>
                  DrawRectangleRec (Rect, S.Theme.Dark_Color);

               when Chess.Light =>
                  DrawRectangleRec (Rect, S.Theme.Light_Color);
            end case;

            if Ref.Is_Occupied then
               Draw_Piece (S, Rect, Ref.Piece);
            end if;
         end loop;
      end loop;
   end Draw_Squares;

   procedure Draw_Piece
     (S : State_Type; Rectangle : Raylib.Rectangle; Piece : Chess.Piece_Type)
   is
      Sprite : constant Piece_Sprite :=
        Piece_Sprite_Maps.Element (S.Pieces_Sprites, Piece);
      Unit   : constant C_Float := C_Float (S.Pieces_Sprite_Dimensions);
      Factor : constant Natural :=
        Natural'Max (1, Natural (C_Float'Floor (Rectangle.width / Unit)));
      Size   : constant C_Float := C_Float (Factor) * Unit;
      Center : constant Vector2 := Rect_Center_Position (Rectangle, Size, Size);
      -- snap to whole pixels so the quad never straddles a pixel boundary
      Corner : constant Vector2 :=
        (x => C_Float'Floor (Center.x), y => C_Float'Floor (Center.y));
   begin
      DrawTexturePro
        (S.Pieces_Texture,
         Sprite.Source,
         (x      => Corner.x,
          y      => Corner.y,
          width  => Size,
          height => Size),
         (x => 0.0, y => 0.0),
         0.0,
         White);
   end Draw_Piece;

   function Square_Rect
     (State : State_Type; Square : Chess.Square_Type) return Rectangle
   is
      Col  : Integer := Chess.File_Type'Pos (Square.File);
      Row  : Integer := 8 - Integer (Square.Rank);
      Size : constant C_float := C_float (State.Square_Size);
   begin
      if State.Orientation = Black_Bottom then
         Col := 7 - Col;
         Row := 7 - Row;
      end if;

      return
        (x      => C_float (State.Border_Size) + C_float (Col) * Size,
         y      => C_float (State.Border_Size) + C_float (Row) * Size,
         width  => Size,
         height => Size);
   end Square_Rect;

   function Border_Rank_Rect
     (State : State_Type; Rank : Chess.Rank_Type) return Raylib.Rectangle
   is
      Row : Integer;
   begin
      case State.Orientation is
         when White_Bottom =>
            Row := 7 - Integer (Chess.Rank_Index (Rank));

         when Black_Bottom =>
            Row := Integer (Chess.Rank_Index (Rank));
      end case;

      return
        (x      => 0.0,
         y      =>
           C_float (State.Border_Size)
           + C_float (Row) * C_float (State.Square_Size),
         width  => C_float (State.Border_Size),
         height => C_float (State.Square_Size));
   end Border_Rank_Rect;

   function Border_File_Rect
     (State : State_Type; File : Chess.File_Type) return Raylib.Rectangle
   is
      Col : Integer;
   begin
      case State.Orientation is
         when White_Bottom =>
            Col := Integer (Chess.File_Index (File));

         when Black_Bottom =>
            Col := 7 - Integer (Chess.File_Index (File));
      end case;

      return
        (x      =>
           C_float (Col)
           * C_float (State.Square_Size)
           + C_Float (State.Border_Size),
         y      => C_float (State.Board_Dimensions - State.Border_Size),
         width  => C_float (State.Square_Size),
         height => C_float (State.Border_Size));
   end Border_File_Rect;

   function Rect_Center_Position
     (Rect : Rectangle; Width, Height : C_float) return Vector2 is
   begin
      return
        (x => Rect.x + (Rect.width - Width) / 2.0,
         y => Rect.y + (Rect.height - Height) / 2.0);
   end Rect_Center_Position;

   -- we have to separate this because sprites can only be loaded once the raylib window has been initialized
   -- which gives access to the GPU
   procedure Init_Sprites (State : in out State_Type) is
   begin
      Init_Piece_Sprites (State);
   end Init_Sprites;

   procedure Init_Piece_Sprites (S : in out State_Type) is
      Sprite_Scale : constant Scale_Type := 0.97;

      function Sprite_Rect (col, row : Integer) return Raylib.Rectangle is
      begin
         return
           (x      => C_float (col) * C_float (S.Pieces_Sprite_Dimensions),
            y      => C_float (row) * C_float (S.Pieces_Sprite_Dimensions),
            width  => C_float (S.Pieces_Sprite_Dimensions),
            height => C_float (S.Pieces_Sprite_Dimensions));
      end Sprite_Rect;
   begin
      S.Pieces_Texture := Raylib.LoadTexture ("assets/pieces-sprite.png");
      SetTextureFilter (S.Pieces_Texture, TEXTURE_FILTER_POINT);

      Piece_Sprite_Maps.Clear (S.Pieces_Sprites);
      for p in Chess.Kind_Type loop
         Piece_Sprite_Maps.Insert
           (S.Pieces_Sprites,
            Chess.WHT (p),
            (Source => Sprite_Rect (Chess.Kind_Type'Pos (p), 0),
             Scale  => Sprite_Scale));

         Piece_Sprite_Maps.Insert
           (S.Pieces_Sprites,
            Chess.BLK (p),
            (Source => Sprite_Rect (Chess.Kind_Type'Pos (p), 1),
             Scale  => Sprite_Scale));
      end loop;

   end Init_Piece_Sprites;
end UI.Gui;
