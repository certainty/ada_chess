------------------------------------------------------------------------------
-- Pure GUI configuration, known before the window exists.
-- Ported from the Haskell UI/Gui/Config.hs.
--
-- Layout values derive the window dimensions; the theme colors and the
-- engine settings live here too so the whole look-and-feel of the GUI is
-- described in one place.
------------------------------------------------------------------------------

with Raylib;

package Ui.Config
is

   type Config_Type is record
      Square_Size  : Positive;  -- pixels per board square
      Border_Size  : Positive;  -- border strip width
      Panel_Width  : Positive;  -- move history panel width
      Sprite_Size  : Positive;  -- sprite dimension within the sheet
      Dark_Color   : Raylib.Color;
      Light_Color  : Raylib.Color;
      Vs_Engine    : Boolean;   -- False: human vs human; True: engine plays Dark
      Engine_Depth : Positive;  -- max search depth for the engine's moves
      Engine_Time_MS : Positive; -- time budget per engine move (milliseconds)
      Use_Book     : Boolean;   -- check Polyglot opening book before searching
   end record;

   -- Board pixel dimension (squares plus both border strips).
   function Board_Dim (C : Config_Type) return Positive is
     (C.Square_Size * 8 + 2 * C.Border_Size);

   -- Full window dimensions: board plus the side panel.
   function Window_Width (C : Config_Type) return Positive is
     (Board_Dim (C) + C.Panel_Width);

   function Window_Height (C : Config_Type) return Positive is
     (Board_Dim (C));

   -- The default configuration: human vs human, standard theme.
   Default_Config : constant Config_Type :=
     (Square_Size     => 60,
      Border_Size     => 30,
      Panel_Width     => 255,
      Sprite_Size     => 45,
      Dark_Color      => (110, 127, 92, 255),
      Light_Color     => (228, 223, 170, 255),
      Vs_Engine       => False,
      Engine_Depth    => 3,
      Engine_Time_MS  => 1000,
      Use_Book        => True);

   -- Duration of a piece move animation in seconds.
   Move_Animation_Duration : constant Float := 0.25;

   -- Like Default_Config, but the engine plays Dark (Player_B).
   function Engine_Config (Depth : Positive := 3) return Config_Type;

   -- Engine strength presets (1-10). Higher = stronger.
   -- Level 1: beginner (depth 1, 50ms, no book)
   -- Level 5: club player (depth 3, 500ms, book)
   -- Level 10: full strength (unlimited depth, 5000ms, book)
   function Level_Config (Level : Positive) return Config_Type;

end Ui.Config;
