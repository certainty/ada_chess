with Ada.Containers.Hashed_Maps;
with Ada.Strings.Hash;

with interfaces.C; use Interfaces.C;
with Raylib;

with Chess;

package UI.Gui is
   type State_Type is private;

   function Init_State return State_Type;
   procedure Run_Game_Loop (S: in out State_Type);

private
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
      Square_Size              : Positive := 60;
      Border_Size              : Positive := 30;
      Dimensions               : Positive := 60 * 8 + 2 * 30;
      Pieces_Sprite_Dimensions : Positive := 45;
      Pieces_Sprites           : Piece_Sprite_Maps.Map;
      Pieces_Texture           : Raylib.Texture;
   end record;

   procedure Init_Sprites (State : in out State_Type);
   procedure Init_Piece_Sprites (S: in out State_Type);
end UI.Gui;
