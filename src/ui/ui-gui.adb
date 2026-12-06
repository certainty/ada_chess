with Raylib;         use Raylib;
with Ada.Exceptions; use Ada.Exceptions;
with Chess;

package body UI.Gui is
   function Init_State return State_Type is
      S : State_Type;
   begin
      return S;
   end Init_State;

   procedure Run_Game_Loop (S: in out State_Type) is
   begin
      InitWindow(int(S.Dimensions), int(S.Dimensions), "chess");
      Init_Piece_Sprites (S);
     
      SetTargetFPS (60);
      loop
         exit when WindowShouldClose;

         BeginDrawing;
         ClearBackground (Raylib.LIGHTGRAY);
         EndDrawing;
      end loop;
      CloseWindow;
         
   end Run_Game_Loop;

   -- we have to separate this because sprites can only be loaded once the raylib window has been initialized
   -- which gives access to the GPU
   procedure Init_Sprites (State : in out State_Type) is
   begin
      Init_Piece_Sprites (State);
   end Init_Sprites;

   procedure Init_Piece_Sprites (S : in out State_Type) is
      Sprite_Scale : constant Scale_Type := 0.99;

      function Sprite_Rect (col, row : Integer) return Raylib.Rectangle is
      begin
         return
           (x      => C_float (col) * C_float(S.Pieces_Sprite_Dimensions),
            y      => C_float (row) * C_float(S.Pieces_Sprite_Dimensions),
            width  => C_float (S.Pieces_Sprite_Dimensions),
            height => C_float (S.Pieces_Sprite_Dimensions));
      end Sprite_Rect;
   begin
      -- TODO: check that the Sate is initialized before going on here.
      -- Initialized means that raylib has run initWindow
      S.Pieces_Texture := Raylib.LoadTexture ("assets/pieces-sprite.png");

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

-- package body UI.Gui is
--    CELL_SIZE : constant := 20;

--    function MakeState (B : Board.TenByTwelve.Repr) return State is
--    begin
--       return (B => B, Board_Size => 80, Is_Deinitialized => False);
--    end MakeState;

--    procedure Initialize (S : in out State) is
--    begin
--       InitWindow
--         (int (S.Board_Size * CELL_SIZE),
--          int (S.Board_Size * CELL_SIZE),
--          "Ada Chess");
--    end Initialize;

--    procedure Deinitialize (S : in out State) is
--    begin
--       if not S.Is_Deinitialized then
--          CloseWindow;
--       end if;
--       S.Is_Deinitialized := True;
--    end Deinitialize;

--    procedure Cycle (S : in out State) is
--    begin
--       while not WindowShouldClose loop
--          Handle_Input (S);
--          Update (S);
--          Draw (S);
--       end loop;
--    end Cycle;

--    procedure Handle_Input (S : in out State) is
--    begin
--       null;
--    end Handle_Input;

--    procedure Update (S : in out State) is
--    begin
--       null;
--    end Update;

--    procedure Draw (S : State) is
--    begin
--       BeginDrawing;
--       ClearBackground (Raylib.WHITE);
--       -- Let's draw the board

--       EndDrawing;
--       -- TODO: find out how to simulate running EndDrawing in some kind
--       -- of finally block
--    end Draw;
-- end UI.Gui;
