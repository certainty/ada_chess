with Ada.Containers.Hashed_Maps;
with Ada.Strings.Hash;

with interfaces.C; use Interfaces.C;
with Raylib;

with Chess;

package UI.Gui is
   type State_Type is private;

   type Board_Theme is record
      Dark_Color  : Raylib.Color;
      Light_Color : Raylib.Color;
   end record;

   Default_Theme : constant Board_Theme :=
     (Dark_Color  => (r => 110, g => 127, b => 92, a => 255),
      Light_Color => (r => 228, g => 223, b => 170, a => 255));

   function Init_State return State_Type;
   procedure Run_Game_Loop (S : in out State_Type);

private
   type Board_Orientation is (White_Bottom, Black_Bottom);

   subtype Scale_Type is Float range 0.0 .. 1.0;

   type Piece_Sprite is record
      Source : Raylib.Rectangle;
      Scale  : Scale_Type;
   end record;

   package Piece_Sprite_Maps is new
     Ada.Containers.Hashed_Maps
       (Key_Type        => Chess.Piece_Type,
        Element_Type    => Piece_Sprite,
        Hash            => Chess.Hash_Piece,
        Equivalent_Keys => Chess.Equal_Pieces);

   type State_Type is record
      Is_Initialized           : Boolean := False;
      Orientation              : Board_Orientation := White_Bottom;
      Square_Size              : Positive := 60;
      Border_Size              : Positive := 30;
      Board_Dimensions         : Positive := 60 * 8 + 2 * 30;
      Theme                    : Board_Theme := Default_Theme;
      Pieces_Sprite_Dimensions : Positive := 45;
      Pieces_Sprites           : Piece_Sprite_Maps.Map;
      Pieces_Texture           : Raylib.Texture;
      Panel_Width              : Positive := 255;
      Position                 : Chess.Position_Type := Chess.Start_Position;
   end record;

   procedure Init_Sprites (State : in out State_Type);
   procedure Init_Piece_Sprites (S : in out State_Type);

   function Square_Rect
     (State : State_Type; Square : Chess.Square_Type) return Raylib.Rectangle;

   function Border_Rank_Rect
     (State : State_Type; Rank : Chess.Rank_Type) return Raylib.Rectangle;

   function Border_File_Rect
     (State : State_Type; File : Chess.File_Type) return Raylib.Rectangle;

   -- Computes the position inside the rectangle to center an object with Width and Height
   function Rect_Center_Position
     (Rect : Raylib.Rectangle; Width, Height : C_float) return Raylib.Vector2;

   procedure Draw_Borders (S : State_Type);

   procedure Draw_Squares (S : State_Type);

   procedure Draw_Piece
     (S : State_Type; Rectangle : Raylib.Rectangle; Piece : Chess.Piece_Type);
end UI.Gui;
